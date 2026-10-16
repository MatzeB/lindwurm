use llparse::{llvm_parse, llvm_print};

#[test]
fn multiline_call_targets_assembly_bundles_and_expression_operands_roundtrip() {
    let module =
        llvm_parse::parse_module(include_str!("fixtures/instruction_continuations.ll")).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(
        output.contains("call i32 @callee(i32 %x) nounwind memory(none) [ \"deopt\"(i32 %x) ]")
    );
    assert!(output.contains("first\\0A;still assembly\\0Alast"));
    assert!(output.contains("ret i32 add (i32 1, i32 2)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    let (_, function) = module.functions().nth(1).unwrap();
    assert_eq!(
        module
            .block(function.blocks()[0])
            .unwrap()
            .instructions()
            .len(),
        6
    );
}

#[test]
fn a_bad_following_instruction_keeps_its_physical_line() {
    let error = llvm_parse::parse_module(
        "define void @f() {\nentry:\n call void @callee()\n bogus\n}\ndeclare void @callee()\n",
    )
    .unwrap_err();
    assert_eq!(error.line, 4);
    let error =
        llvm_parse::parse_module("define i32 @f() {\nentry:\n ret i32 0\n bogus\n}\n").unwrap_err();
    assert_eq!(error.line, 4);
}

#[test]
fn exception_destinations_and_landingpad_clauses_can_continue_across_lines() {
    let source = "declare i32 @personality(...)\ndeclare void @callee()\ndefine void @f() personality ptr @personality {\nentry:\n invoke void @callee()\n   to label %ok\n   unwind label %handler\nok:\n ret void\nhandler:\n %exception = landingpad { ptr, i32 }\n   cleanup catch ptr\n     null\n resume { ptr, i32 } %exception\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    let compact = output.split_whitespace().collect::<Vec<_>>().join(" ");
    assert!(compact.contains("invoke void @callee() to label %ok unwind label %handler"));
    assert!(compact.contains("cleanup catch ptr null"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}
