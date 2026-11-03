use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = "declare i32 @llvm.abs.i32(i32, i1)\ndeclare i32 @other(i32)\n";

#[test]
fn intrinsic_attributes_are_assigned_on_request_and_kept_as_written_otherwise() {
    let text = |assign| {
        let options = llvm_parse::ParseOptions {
            llvm_intrinsic_attributes: assign,
            ..Default::default()
        };
        let module = llvm_parse::parse_module_with_options(SOURCE, options).unwrap();
        llvm_print::print_module(&module).unwrap()
    };
    // LLVM's reader replaces the declaration's attributes, immarg included.
    let assigned = text(true);
    assert!(
        assigned.contains("declare i32 @llvm.abs.i32(i32, i1 immarg) nocallback"),
        "{assigned}"
    );
    assert!(assigned.contains("declare i32 @other(i32)\n"), "{assigned}");
    // Off, the function attributes stay as written. The reader still marks
    // the immediate parameters, which call checking relies on.
    assert_eq!(
        text(false),
        "declare i32 @llvm.abs.i32(i32, i1 immarg)\ndeclare i32 @other(i32)\n"
    );
    // The default is LLVM's reader.
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(SOURCE).unwrap()).unwrap(),
        assigned
    );
}
