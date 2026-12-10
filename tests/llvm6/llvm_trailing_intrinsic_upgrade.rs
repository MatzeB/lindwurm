use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};
use std::io::Write;
use std::process::{Command, Stdio};

fn stable(source: &str) -> (Module, String) {
    let m = llvm_parse::parse_module(source).unwrap();
    m.verify().unwrap();
    let text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    (m, text)
}

fn run(tool: &std::ffi::OsStr, args: &[&str], source: &str) -> String {
    let mut child = Command::new(tool)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(source.as_bytes())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).unwrap()
}

fn llvm_check(source: &str) {
    if let Some(opt) = std::env::var_os("LLVM_OPT") {
        run(&opt, &["-passes=verify", "-disable-output", "-"], source);
    }
}

fn calls(m: &Module) -> Vec<InstructionId> {
    m.functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .filter(|&id| m.instruction(id).unwrap().opcode == Opcode::Call)
        .collect()
}

fn argument_constant(m: &Module, call: InstructionId, index: usize) -> &Constant {
    let slot = m
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[index];
    let value = m.operand(slot).unwrap().value.unwrap();
    m.value(value).unwrap().constant.as_ref().unwrap()
}

#[test]
fn legacy_families_become_shared_typed_declarations_with_native_default_operands() {
    let source = include_str!("../fixtures/trailing_intrinsic_upgrade.ll");
    llvm_check(source);
    let (m, text) = stable(source);
    let unverified = llvm_parse::parse_module_unverified(source).unwrap();
    unverified.verify().unwrap();
    assert_eq!(llvm_print::print_module(&unverified).unwrap(), text);
    llvm_check(&text);
    let calls = calls(&m);
    assert_eq!(calls.len(), 10);
    for &call in &calls[..4] {
        assert_eq!(argument_constant(&m, call, 1), &Constant::Bool(false));
        assert_eq!(
            m.instruction(call)
                .unwrap()
                .call_properties()
                .unwrap()
                .argument_types
                .len(),
            2
        );
    }
    for (index, flags) in [
        (4, [false, false, false]),
        (5, [false, true, false]),
        (6, [false, true, true]),
        (7, [false, false, false]),
        (8, [true, false, false]),
    ] {
        for (arg, expected) in flags.into_iter().enumerate() {
            assert_eq!(
                argument_constant(&m, calls[index], arg + 1),
                &Constant::Bool(expected)
            );
        }
    }
    assert_eq!(argument_constant(&m, calls[9], 2), &Constant::TokenNone);
    let shared = m.named_global(b"llvm.objectsize.i64.p0").unwrap();
    for &call in &calls[4..8] {
        let callee = m.instruction(call).unwrap().call_operands().unwrap().callee;
        assert_eq!(m.operand(callee).unwrap().value, Some(shared));
    }
    assert!(m.named_global(b"llvm.objectsize.i32.p3").is_some());
    assert!(m.named_global(b"llparse.upgrade.0").is_some());
    assert!(m.named_global(b"llparse.upgrade.1").is_none());
    assert!(!text.contains("p0i8"));
    assert!(text.contains("!{null, null}"));
    assert_eq!(m.functions().count(), 8);
}

#[test]
fn modern_forms_keep_their_explicit_flags_and_call_attributes() {
    let source = "declare i8 @llvm.ctlz.i8(i8,i1)\ndeclare i1 @llvm.coro.end(ptr,i1,token)\ndefine i8 @f(i8 %x) {\nentry:\n %r = tail call i8 @llvm.ctlz.i8(i8 %x,i1 true) nounwind\n ret i8 %r\n}\n";
    let (m, text) = stable(source);
    let call = calls(&m)[0];
    assert_eq!(argument_constant(&m, call, 1), &Constant::Bool(true));
    assert!(text.contains("tail call"));
    assert!(text.contains("nounwind"));
    llvm_check(&text);
}

#[test]
fn incompatible_legacy_signatures_or_canonical_collisions_are_rejected() {
    for source in [
        "declare i32 @llvm.ctlz.i32(i16)\n",
        "declare i64 @llvm.objectsize.i64(ptr,i32)\n",
        "declare i32 @llvm.coro.end(ptr,i1)\n",
        "declare i64 @llvm.objectsize.i64.old(ptr,i1)\n@llvm.objectsize.i64.p0 = global i8 0\n",
        "declare i64 @llvm.objectsize.i64.old(ptr,i1)\ndeclare i64 @llvm.objectsize.i64.p0(ptr,i1,i1,i1,...)\n",
    ] {
        assert!(llvm_parse::parse_module(source).is_err(), "{source}");
    }
}

#[test]
fn variadic_legacy_declaration_uses_concrete_fixed_inputs_for_the_replacement() {
    let source = "declare i8 @llvm.ctlz.i8(i8,...)\ndefine i8 @f(i8 %x) {\nentry:\n %r = call i8 (i8,...) @llvm.ctlz.i8(i8 %x)\n ret i8 %r\n}\n";
    llvm_check(source);
    let (m, text) = stable(source);
    let properties = m
        .instruction(calls(&m)[0])
        .unwrap()
        .call_properties()
        .unwrap();
    assert_eq!(
        properties.function_type.map(|t| m.ty(t)),
        Some(&Type::Function {
            result: TypeRef::I8,
            parameters: vec![TypeRef::I8, TypeRef::I1],
            variadic: false,
        })
    );
    llvm_check(&text);
}

#[test]
fn upgraded_defaults_preserve_zero_counts_and_objectsize_results_when_executed() {
    let mut source = String::from(
        "@g = global [37 x i8] zeroinitializer\ndeclare i8 @llvm.ctlz.i8(i8)\ndeclare i8 @llvm.cttz.i8(i8)\ndeclare i42 @llvm.ctlz.i42(i42)\ndeclare i42 @llvm.cttz.i42(i42)\ndeclare i64 @llvm.objectsize.i64(ptr,i1)\ndeclare i64 @llvm.objectsize.i64.p0i8(ptr,i1,i1)\ndefine i32 @main() {\nentry:\n",
    );
    let mut checks = Vec::new();
    let mut add_check = |ty: &str, expression: String, expected: u64| {
        let i = checks.len();
        source.push_str(&format!(
            " %r{i} = {expression}\n %bad{i} = icmp ne {ty} %r{i}, {expected}\n"
        ));
        checks.push(format!("%bad{i}"));
    };
    for value in 0..=255u8 {
        for (op, expected) in [
            ("ctlz", value.leading_zeros()),
            ("cttz", value.trailing_zeros()),
        ] {
            add_check(
                "i8",
                format!("call i8 @llvm.{op}.i8(i8 {value})"),
                u64::from(expected),
            );
        }
    }
    for value in [0u64, 1, 1 << 41, (1 << 42) - 1] {
        for (op, expected) in [
            ("ctlz", value.leading_zeros() - 22),
            ("cttz", value.trailing_zeros().min(42)),
        ] {
            add_check(
                "i42",
                format!("call i42 @llvm.{op}.i42(i42 {value})"),
                u64::from(expected),
            );
        }
    }
    add_check(
        "i64",
        "call i64 @llvm.objectsize.i64(ptr @g,i1 false)".into(),
        37,
    );
    add_check(
        "i64",
        "call i64 @llvm.objectsize.i64(ptr null,i1 false)".into(),
        0,
    );
    add_check(
        "i64",
        "call i64 @llvm.objectsize.i64.p0i8(ptr null,i1 false,i1 true)".into(),
        u64::MAX,
    );
    let mut combined = checks[0].clone();
    for (i, check) in checks.iter().enumerate().skip(1) {
        source.push_str(&format!(" %any{i} = or i1 {combined}, {check}\n"));
        combined = format!("%any{i}");
    }
    source.push_str(&format!(
        " %status = zext i1 {combined} to i32\n ret i32 %status\n}}\n"
    ));
    let (_, upgraded) = stable(&source);
    llvm_check(&source);
    llvm_check(&upgraded);
    if let (Some(opt), Some(lli)) = (std::env::var_os("LLVM_OPT"), std::env::var_os("LLVM_LLI")) {
        for program in [&source, &upgraded] {
            let folded = run(&opt, &["-passes=instcombine", "-S", "-"], program);
            run(&lli, &["-"], &folded);
        }
    }
}
