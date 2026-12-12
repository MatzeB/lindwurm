use llparse::llvm_ir::{
    AttributeKind, BranchOperands, Constant, InstructionOperands, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::{AddressSpaces, parse_type, parse_type_with_address_spaces};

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
    let result = child.wait_with_output().unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
}

#[test]
fn branch_types_and_punctuated_operands_do_not_require_intervening_spaces() {
    for (condition, target) in [
        ("i1%c", "label%left"),
        ("i1\t%c", "label\t%left"),
        ("i1 %c", "label %left"),
        ("i1%\"c\"", "label%\"left\""),
    ] {
        let source = format!(
            "define i32 @f(i1 %c) {{\nentry:\n br {condition}, {target}, label%right\nleft:\n br label%exit\nright:\n br label%exit\nexit:\n %r = phi i32 [1,%left], [2,%right]\n ret i32 %r\n}}\n"
        );
        llvm_check(&source);
        let m = llvm_parse::parse_module(&source).unwrap();
        let (_, f) = m.functions().next().unwrap();
        let blocks = f.blocks();
        let branch = m.block(blocks[0]).unwrap().instructions()[0];
        let Some(InstructionOperands::Branch(BranchOperands::Conditional { condition, .. })) =
            m.instruction(branch).unwrap().operand_roles()
        else {
            panic!("expected typed branch roles");
        };
        assert_eq!(m.operand(condition).unwrap().value, Some(f.arguments()[0]));
        assert_eq!(m.successors(blocks[0]).unwrap(), [blocks[1], blocks[2]]);
        assert_eq!(m.predecessors(blocks[3]).unwrap(), [blocks[1], blocks[2]]);
        let text = llvm_print::print_module(&m).unwrap();
        llvm_check(&text);
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
            text
        );
    }
    for branch in [
        "br i2%c, label%left, label%right",
        "br i1%c, i32 0, label%right",
        "br i1%c, label%left",
        "br i1%c",
        "br label%left, label%right, label%left",
        "br label_extra%left",
    ] {
        let source = format!(
            "define void @f(i1 %c) {{\nentry:\n {branch}\nleft:\n ret void\nright:\n ret void\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{branch}");
    }
}

#[test]
fn call_attributes_end_before_signed_and_unsigned_hexadecimal_values() {
    for (ty, literal, expected) in [
        ("i8", "u0xFF", "-1"),
        ("i16", "s0x080", "-128"),
        ("i32", "u0x85FE3A92", "-2046936430"),
        (
            "i129",
            "u0x100000000000000000000000000000000",
            "-340282366920938463463374607431768211456",
        ),
    ] {
        for attributes in ["", "noundef ", "noundef signext "] {
            let source = format!(
                "declare void @sink({ty})\ndefine void @f() {{\nentry:\n call void @sink({ty} {attributes}{literal})\n ret void\n}}\n"
            );
            llvm_check(&source);
            for parse in [
                llvm_parse::parse_module,
                llvm_parse::parse_module_unverified,
            ] {
                let m = parse(&source).unwrap();
                m.verify().unwrap();
                let call = m
                    .functions()
                    .flat_map(|(_, f)| f.blocks())
                    .flat_map(|&b| m.block(b).unwrap().instructions())
                    .copied()
                    .find(|&id| m.instruction(id).unwrap().opcode == Opcode::Call)
                    .unwrap();
                let slot = m
                    .instruction(call)
                    .unwrap()
                    .call_operands()
                    .unwrap()
                    .arguments[0];
                let value = m.operand(slot).unwrap().value.unwrap();
                let Some(Constant::Integer(integer)) = m.value(value).unwrap().constant() else {
                    panic!("expected native integer");
                };
                assert_eq!(integer.to_string(), expected);
                assert_eq!(
                    m.call_argument_has_attribute(call, 0, AttributeKind::NoUndef)
                        .unwrap(),
                    !attributes.is_empty()
                );
                let text = llvm_print::print_module(&m).unwrap();
                llvm_check(&text);
                assert_eq!(
                    llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
                    text
                );
            }
        }
    }
    for argument in [
        "u0x",
        "s0xGG",
        "u0x1junk",
        "noundef u0x",
        "unknown_attribute u0x1",
    ] {
        let source = format!(
            "declare void @sink(i32)\ndefine void @f() {{\nentry:\n call void @sink(i32 {argument})\n ret void\n}}\n"
        );
        assert!(llvm_parse::parse_module(&source).is_err(), "{argument}");
    }
}

#[test]
fn attribute_group_delimiters_and_addrspace_parentheses_are_independent_tokens() {
    let source = "target datalayout = \"e-p1:64:64\"\ndeclare void @callee(ptr addrspace (1)) #0\ndefine void @f(ptr addrspace (1) %p) #0 {\nentry:\n call void @callee(ptr addrspace (1) %p) #0\n ret void\n}\nattributes\t#0\t=  {\"probe-stack\"=\"inline-asm\" nounwind}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("ptr addrspace(1) %p"));
    assert!(output.contains("attributes #0 = { \"probe-stack\"=\"inline-asm\" nounwind }"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    for group in [
        "attributes #0={nounwind}",
        "attributes #0 =  {nounwind}",
        "attributes\t#0\t=\t{ nounwind }",
        "attributes\n#0\n=\n{\n nounwind\n}",
    ] {
        llvm_parse::parse_module(format!("declare void @f() #0\n{group}\n")).unwrap();
    }
    for group in [
        "attributes_extra #0={nounwind}",
        "attributes #0{nounwind}",
        "attributes #x={nounwind}",
        "attributes # 0={nounwind}",
        "attributes #+0={nounwind}",
        "attributes #0=nounwind}",
        "attributes #0={nounwind} junk",
    ] {
        assert!(
            llvm_parse::parse_module(format!("{group}\n")).is_err(),
            "{group}"
        );
    }
}

#[test]
fn type_counts_and_address_spaces_accept_unsigned_hexadecimal_with_checked_bounds() {
    for (source, canonical) in [
        ("[u0x30000001 x i8]", "[805306369 x i8]"),
        ("[u0xFFFFFFFFFFFFFFFF x i8]", "[18446744073709551615 x i8]"),
        ("[u0x000000000000000000000004 x i8]", "[4 x i8]"),
        ("<u0x4 x i32>", "<4 x i32>"),
        ("<vscale x u0x4 x i32>", "<vscale x 4 x i32>"),
        ("ptr addrspace (u0xF)", "ptr addrspace(15)"),
        ("i8 addrspace (u0xF) *", "i8 addrspace(15)*"),
        (
            "target(\"example\", i32, u0x10)",
            "target(\"example\", i32, 16)",
        ),
    ] {
        let (ty, consumed) = parse_type(source).unwrap();
        assert_eq!(consumed, source.len(), "{source}");
        assert_eq!(ty.to_string(), canonical);
    }
    for source in [
        "[u0x10000000000000000 x i8]",
        "[s0x1 x i8]",
        "[u0x x i8]",
        "[u0x1G x i8]",
        "[u0x1xi8]",
        "ptr addrspace (u0x1000000)",
        "target(\"example\", u0x100000000)",
    ] {
        assert!(parse_type(source).is_err(), "{source}");
    }
}

#[test]
fn symbolic_address_spaces_allow_whitespace_and_upgrade_legacy_pointer_types() {
    let spaces = AddressSpaces {
        globals: 7,
        program: 8,
        alloca: 9,
    };
    for (source, expected) in [
        ("ptr addrspace ( \"G\" )", 7),
        ("ptr addrspace ( \"P\" )", 8),
        ("ptr addrspace ( \"A\" )", 9),
    ] {
        let mut types = llparse::llvm_ir::TypeTable::new();
        let (ty, consumed) = parse_type_with_address_spaces(&mut types, source, spaces).unwrap();
        assert_eq!(
            types[ty],
            Type::Pointer {
                address_space: expected
            }
        );
        assert_eq!(consumed, source.len());
    }
    let module = llvm_parse::parse_module(
        "@g = external global [u0x10 x i8]\n@p = global i8 addrspace (1) * null\n",
    )
    .unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("@g = external global [16 x i8]"));
    assert!(output.contains("@p = global ptr addrspace(1) null"));
}
