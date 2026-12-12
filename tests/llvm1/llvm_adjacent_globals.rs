use llparse::llvm_ir::{Constant, Module, ValueKind};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/adjacent_globals.ll");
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
fn adjacent_definitions_preserve_links_properties_and_scope() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    assert_eq!(module.globals().count(), 10);
    let globals = module.globals().collect::<Vec<_>>();
    let first = globals[0].1;
    let pointer = module
        .operand(globals[1].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(pointer, first.value);
    assert_eq!(first.alignment, Some(4));
    let forward = module
        .operand(globals[4].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert_eq!(forward, globals[5].1.value);
    assert!(matches!(
        module.value(forward).unwrap().kind,
        ValueKind::Global(_)
    ));
    assert_eq!(module.globals().nth(7).unwrap().1.attributes().len(), 1);
    let output = stable(&module);
    assert!(output.contains("first\\0A@not_a_definition = literal\\0Alast"));
    assert!(output.contains("c\"@fake = global\""));
    assert!(!output.contains("@ignored"));
    let bytes = module
        .operand(globals[2].1.initializer.unwrap())
        .unwrap()
        .value
        .unwrap();
    assert!(
        matches!(module.value(bytes).unwrap().constant(),Some(Constant::ByteString(bytes)) if bytes==b"@fake = global")
    );
}
#[test]
fn assignment_lookahead_crosses_lines_and_comments_without_splitting_references() {
    let source =
        "@p = global ptr\n @a\n@a\n ; name and assignment are separate tokens\n =\n global i32 0\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.globals().count(), 2);
    let globals = module.globals().collect::<Vec<_>>();
    assert_eq!(
        module
            .operand(globals[0].1.initializer.unwrap())
            .unwrap()
            .value,
        Some(globals[1].1.value)
    );
    stable(&module);
    let module = llvm_parse::parse_module("@0 = global ptr @1@1 = global i8 0\n").unwrap();
    assert_eq!(module.globals().count(), 2);
    stable(&module);
    let module = llvm_parse::parse_module("@\"\" =\n global\n i32\n 0\n").unwrap();
    assert_eq!(module.globals().count(), 1);
    stable(&module);
}

#[test]
fn module_keywords_remain_valid_function_block_names() {
    for name in ["global", "constant", "define", "declare", "attributes"] {
        let source =
            format!("define i32 @f() {{\nentry:\n br label %{name}\n{name}:\n ret i32 1\n}}\n");
        let module = llvm_parse::parse_module(&source).unwrap();
        assert_eq!(module.functions().next().unwrap().1.blocks().len(), 2);
        stable(&module);
    }
}
#[test]
fn subsequent_global_errors_keep_their_physical_start_line() {
    let source = "@a = global [2 x i8] [\n i8 1,\n i8 2]@bad = global what 0\n";
    assert_eq!(llvm_parse::parse_module(source).unwrap_err().line, 3);
    let source = "@a = global i32 0\n@bad\n ; comment\n = global what 0\n";
    assert_eq!(llvm_parse::parse_module(source).unwrap_err().line, 2);
    assert_eq!(
        llvm_parse::parse_module("@a = global i32 0@a = global i32 1\n")
            .unwrap_err()
            .line,
        1
    );
}
#[test]
fn apparent_definitions_in_function_bodies_are_not_hoisted_into_module_scope() {
    let source = "define void @f() {\nentry:\n @bad = global i8 0\n ret void\n}\n";
    assert!(llvm_parse::parse_module(source).is_err());
    let source = "@p = global ptr getelementptr ([2 x i8], ptr @a, i64 0, i64 1)@a = global [2 x i8] c\"xx\"\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.globals().count(), 2);
    stable(&module);
}
