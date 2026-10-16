use llparse::{llvm_parse, llvm_print};

#[test]
fn instruction_keywords_end_at_punctuation_and_flags_accept_tabs() {
    let source = "define <2 x i32> @f(<2 x i32> %x, <2 x float> %y, ptr %p) {\nentry:\n  %v = insertelement<2 x i32> %x, i32 7, i32 0\n  %n = add nuw\tnsw<2 x i32> %v, %x\n  %q = lshr exact<2 x i32> %n, %x\n  %a = fneg fast<2 x float> %y\n  %b = uitofp nneg<2 x i32> %q to <2 x float>\n  %g = getelementptr inbounds[4 x i32], ptr %p, i32 0, i32 1\n  ret<2 x i32> %q\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    for expected in [
        "insertelement <2 x i32>",
        "add nuw nsw <2 x i32>",
        "lshr exact <2 x i32>",
        "fneg fast <2 x float>",
        "uitofp nneg <2 x i32>",
        "getelementptr inbounds [4 x i32]",
        "ret <2 x i32>",
    ] {
        assert!(output.contains(expected), "missing {expected}: {output}");
    }
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn instruction_keywords_do_not_split_inside_identifier_tokens() {
    for instruction in [
        "%r = addnuw i32 1, 2",
        "%r = add nuwi32 1, 2",
        "%r = fneg fastfloat 1.0",
        "%r = getelementptr inboundsfoo, ptr null, i32 0",
    ] {
        let source = format!("define void @f() {{\nentry:\n  {instruction}\n  ret void\n}}\n");
        assert!(llvm_parse::parse(&source).is_err(), "{instruction}");
    }
}
