use llparse::llvm_ir::Type;
use llparse::{llvm_parse, llvm_print};
use llvm_parse::{AddressSpaces, parse_type, parse_type_with_address_spaces};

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
        llvm_parse::parse_module(&format!("declare void @f() #0\n{group}\n")).unwrap();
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
            llvm_parse::parse_module(&format!("{group}\n")).is_err(),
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
        let (ty, consumed) = parse_type_with_address_spaces(source, spaces).unwrap();
        assert_eq!(
            ty,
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
