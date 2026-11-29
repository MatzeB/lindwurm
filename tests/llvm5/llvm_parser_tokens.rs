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

#[test]
fn numeric_attributes_end_before_adjacent_value_names() {
    let source = "declare void @callee(ptr, ptr)\ndefine void @f(ptr %p, ptr %q) {\nentry:\n  call void @callee(ptr align 8%p, ptr align 16%q)\n  ret void\n}\n";
    let output = llvm_print::print_module(&llvm_parse::parse(source).unwrap()).unwrap();
    assert!(output.contains("@callee(ptr align 8 %p, ptr align 16 %q)"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn repeated_module_properties_keep_the_last_assignment() {
    let source = "source_filename = \"old\"\ntarget triple = \"old\"\ntarget datalayout = \"e-P1\"\nsource_filename = \"new\"\ntarget triple = \"new\"\ntarget datalayout = \"e-P3\"\ndeclare void @f()\n";
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(module.source_filename(), Some(b"new".as_slice()));
    assert_eq!(module.target_triple(), Some(b"new".as_slice()));
    assert_eq!(
        module.target_data_layout(),
        Some(&llvm_parse::parse_data_layout("e-P3").unwrap())
    );
    assert_eq!(
        module
            .functions()
            .next()
            .unwrap()
            .1
            .properties()
            .address_space,
        3
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("old"));
    for property in ["source_filename", "target triple", "target datalayout"] {
        assert_eq!(output.matches(property).count(), 1);
    }
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn global_initializers_and_references_can_start_on_the_next_line() {
    let source = "@g = global i32\n  42\n@p = global ptr\n  @g\n@aggregate = constant <{ i32, ptr }>\n  <{ i32 1, ptr @g }>\n@external = external global i32\ndeclare void @callee()\n";
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        output,
        "@g = global i32 42\n@p = global ptr @g\n@aggregate = constant <{ i32, ptr }> <{ i32 1, ptr @g }>\n@external = external global i32\ndeclare void @callee()\n"
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn wrapped_global_kinds_keep_native_properties_and_anonymous_item_boundaries() {
    let source = "@\"global constant alias ifunc\" = local_unnamed_addr\n addrspace(1) externally_initialized ; prefix continuation\n global [1 x ptr] [ptr @func], align 8\n@c = internal\n constant i32 7\n@\"\" = global i8 1\n@\"\" = constant [1 x i8] c\"x\"\ndeclare void @func(ptr)\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let globals: Vec<_> = module.globals().map(|(_, global)| global).collect();
    assert_eq!(globals.len(), 4);
    let properties = globals[0].properties();
    assert_eq!(
        properties.unnamed_addr,
        llparse::llvm_ir::UnnamedAddr::Local
    );
    assert_eq!(properties.address_space, 1);
    assert!(properties.externally_initialized);
    assert_eq!(globals[0].alignment, Some(8));
    assert!(!globals[0].constant);
    assert!(globals[1].constant);
    assert!(!globals[2].constant);
    assert!(globals[3].constant);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("externally_initialized global [1 x ptr] [ptr @func], align 8"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn global_storage_keywords_end_at_type_punctuation_without_splitting_identifiers() {
    let source =
        "@a=global[2 x i32][i32 1,i32 2]\n@b=constant<{i8}><{i8 3}>\n@\"\"=global[1 x i8]c\"q\"\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.globals().count(), 3);
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("global [2 x i32] [i32 1, i32 2]"));
    assert!(output.contains("constant <{ i8 }> <{ i8 3 }>"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    for input in [
        "@bad = globali32 0\n",
        "@bad = constantarray [1 x i8] zeroinitializer\n",
    ] {
        assert!(llvm_parse::parse_module(input).is_err());
    }
}

#[test]
fn alias_and_ifunc_kinds_do_not_absorb_following_anonymous_globals() {
    let source = "@base = global i32 0\n@a = alias i32, ptr @base\n@\"\" = global i8 1\n@i = ifunc i32 (), ptr @resolve\n@\"\" = constant i8 2\ndefine ptr @resolve() { ret ptr @impl }\ndefine i32 @impl() { ret i32 1 }\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(module.globals().count(), 3);
    assert_eq!(module.indirect_symbols().count(), 2);
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    for source in [
        "\n@bad = private\n@next = global i32 0\n",
        "\n@bad = global\nconstant i32 0\n",
    ] {
        assert_eq!(llvm_parse::parse_module(source).unwrap_err().line, 2);
    }
}

#[test]
fn metadata_definitions_can_be_adjacent_without_line_breaks() {
    let source = r#"!named = !{!0}!0 = distinct !{!1, !2}!1 = !DIFile(filename: "a)!7=!(.c", directory: "x}")!2 = !{!"{}()", !0}"#;
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("filename: \"a)!7=!(.c\""));
    assert!(output.contains("directory: \"x}\""));
    assert_eq!(
        module
            .named_metadata(module.named_metadata_id("named").unwrap())
            .unwrap()
            .operands
            .len(),
        1
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    let separated = source.replace("}!", "}\n!").replace(")!2", ")\n!2");
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&separated).unwrap()).unwrap(),
        output
    );
}

#[test]
fn compact_function_bodies_keep_nested_values_and_statement_boundaries() {
    let source = "@g = global i32 0\ndefine i32 @f(i32 %x) \"brace\"=\"{}\" prefix { i8, i8 } { i8 1, i8 2 } { entry: %a = add i32 %x, ptrtoint (ptr @g to i32) %b = add i32 %a, 1 br label %exit exit: ret i32 %b }\ndefine { i32, i32 } @pair() { ret { i32, i32 } { i32 1, i32 2 } }\ndefine ptr @address() { ret ptr getelementptr (i8, ptr @g, i64 1) }\ndefine void @assembly() { \"ret\": call void asm sideeffect \"ret } add\", \"\"() ret void }\n";
    let module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    assert_eq!(function.blocks().len(), 2);
    assert_eq!(
        module
            .block(function.blocks()[0])
            .unwrap()
            .instructions()
            .len(),
        3
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("ptrtoint (ptr @g to i32)"));
    assert!(output.contains("prefix { i8, i8 } { i8 1, i8 2 }"));
    assert!(output.contains("ret } add"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn compact_labels_and_closing_braces_preserve_cfg_and_ssa_validation() {
    for source in [
        "define void @f() {entry: ret void}",
        "define void @f() { ret void}",
        "define i32 @f() { %r = add i32 1, 2 ret i32 %r}",
        "define void @f() {entry: br label %next next: ret void}",
        "define void @f() {\nentry: br label %next\nnext: ret void}\n",
        "define void @f() {entry: ret void ret void}",
    ] {
        let module = llvm_parse::parse(source).unwrap();
        let output = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
            output
        );
    }
    for source in [
        "define i32 @f() {entry: ret i32 %missing}",
        "define void @f() {entry: br label %missing}",
        "define void @f() {entry: %x = add i32 1, 2 next: ret void}",
    ] {
        assert!(llvm_parse::parse(source).is_err(), "{source}");
    }
}

#[test]
fn compact_statements_can_follow_multiline_invoke_continuations() {
    let source = "declare void @callee()\ndefine void @f() personality ptr null {\nentry: invoke void @callee()\n  to label %normal unwind label %exception normal: ret void\nexception: %pad = landingpad { ptr, i32 } cleanup resume { ptr, i32 } %pad}\n";
    let module = llvm_parse::parse(source).unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    assert_eq!(function.blocks().len(), 3);
    assert_eq!(
        module.successors(function.blocks()[0]).unwrap(),
        function.blocks()[1..]
    );
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}
