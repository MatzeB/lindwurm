use llparse::{llvm_parse, llvm_print};

#[test]
fn directive_assignments_flags_and_calling_conventions_use_token_boundaries() {
    let module = llvm_parse::parse_module(include_str!("../fixtures/token_boundaries.ll")).unwrap();
    assert_eq!(
        module.source_filename(),
        Some(b"token-boundaries.c".as_slice())
    );
    assert_eq!(
        module.target_triple(),
        Some(b"x86_64-unknown-linux-gnu".as_slice())
    );
    assert_eq!(module.module_asm(), [b"nop".to_vec()]);
    let functions: Vec<_> = module.functions().map(|(_, function)| function).collect();
    assert_eq!(functions[0].calling_convention.number(), 42);
    assert_eq!(functions[1].calling_convention.number(), 42);
    let instructions = module
        .block(functions[1].blocks()[0])
        .unwrap()
        .instructions();
    assert!(
        module
            .instruction(instructions[0])
            .unwrap()
            .memory_properties()
            .unwrap()
            .volatile
    );
    assert!(
        module
            .instruction(instructions[1])
            .unwrap()
            .memory_properties()
            .unwrap()
            .volatile
    );
    assert_eq!(
        module
            .instruction(instructions[2])
            .unwrap()
            .call_properties()
            .unwrap()
            .calling_convention
            .number(),
        42
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("target triple = \"x86_64-unknown-linux-gnu\""));
    assert!(output.contains("tail call cc 42 i32 @callee(i32 %x)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn atomic_and_allocation_keywords_accept_tabs_and_punctuation() {
    let source = "%S = type { i32 }\ndefine void @f(ptr %p, i32 %x, <3 x i32> %v) {\nentry:\n %a = alloca inalloca%S\n %b = load atomic\telementwise<3 x i32>, ptr %p monotonic, align 4\n store atomic\telementwise<3 x i32> %v, ptr %p monotonic, align 4\n %c = atomicrmw volatile\tadd\tptr %p, i32 %x monotonic\n %d = cmpxchg weak\tvolatile\tptr %p, i32 %x, i32 %x monotonic acquire\n ret void\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("alloca inalloca %S"));
    assert!(output.contains("atomicrmw volatile add ptr %p"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn calling_convention_numbers_stay_bounded_and_keywords_do_not_match_prefixes() {
    for prefix in ["cc42", "cc 42", "cc\t42", "riscv_vls_cc ( 256 )"] {
        llvm_parse::parse_module(&format!("declare {prefix} void @f()\n")).unwrap();
    }
    for prefix in [
        "cc1024",
        "cc65536",
        "cc-1",
        "cc",
        "cc42foo",
        "riscv_vls_cc ( 48 )",
    ] {
        assert!(
            llvm_parse::parse_module(&format!("declare {prefix} void @f()\n")).is_err(),
            "{prefix}"
        );
    }
    for input in [
        "source_filename_extra=\"x\"\n",
        "target triple_extra=\"x\"\n",
        "target triple\"x\"\n",
        "define void @f(ptr %p) {\nentry:\n store volatile_extra<2 x i32> zeroinitializer, ptr %p\n ret void\n}\n",
    ] {
        assert!(llvm_parse::parse_module(input).is_err(), "{input}");
    }
}
