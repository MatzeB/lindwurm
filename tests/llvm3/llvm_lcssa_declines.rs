use llparse::llvm_ir::{BlockId, Module};
use llparse::llvm_transform::form_lcssa;
use llparse::{llvm_parse, llvm_print};

const MERGE: &str = include_str!("../fixtures/lcssa_downstream_merge.ll");

fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .copied()
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

/// A value read behind several exits, where no single dedicated exit dominates the use, is left
/// alone, as Python's `form_lcssa` leaves it (LLVM's LCSSA would merge the exits' PHIs): the
/// result is None and the module is unchanged.
#[test]
fn uses_behind_several_exits_decline_and_change_nothing() {
    let token = format!(
        "declare token @llvm.test.token()\ndeclare void @llvm.test.use(token)\n{}",
        MERGE
            .replace(
                "  switch i32",
                "  %t = call token @llvm.test.token()\n  switch i32"
            )
            .replace(
                "  ret i32 %next",
                "  call void @llvm.test.use(token %t)\n  ret i32 %next"
            )
    );
    let sources = [
        MERGE.to_string(),
        MERGE.replace("}\n", "dead:\n  br label %a\n}\n"),
        MERGE.replace("b:\n  br label %join", "b:\n  br label %a"),
        MERGE.replace("join:\n  ret i32 %next", "join:\n  br i1 true, label %repeat, label %exit\nrepeat:\n  br label %join\nexit:\n  ret i32 %next"),
        "define i32 @f(i1 %c, i32 %which, i32 %input) {\nentry:\nbr label %loop\nloop:\nbr i1 %c, label %define, label %latch\ndefine:\n%value = add i32 %input, 1\nswitch i32 %which, label %latch [i32 0, label %a i32 1, label %b]\nlatch:\nbr i1 %c, label %loop, label %unused\nunused:\nret i32 0\na:\nbr label %join\nb:\nbr label %join\njoin:\nret i32 %value\n}\n".to_string(),
        "declare i32 @g()\ndeclare i32 @personality(...)\ndefine i32 @f(i32 %which) personality ptr @personality {\nentry:\nbr label %loop\nloop:\n%value = invoke i32 @g() to label %body unwind label %retry\nbody:\nswitch i32 %which, label %loop [i32 0, label %a i32 1, label %b]\nretry:\n%lp = landingpad {ptr, i32} cleanup\nbr label %loop\na:\nbr label %join\nb:\nbr label %join\njoin:\nret i32 %value\n}\n".to_string(),
        token,
    ];
    for source in &sources {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let header = block(&module, "loop");
        let before = stable(&module);
        assert_eq!(form_lcssa(&mut module, header).unwrap(), None, "{source}");
        assert_eq!(stable(&module), before);
    }
}

#[cfg(debug_assertions)]
#[test]
fn closure_query_checks_scope_and_distinguishes_non_loop_headers() {
    let mut module = llvm_parse::parse_module(MERGE).unwrap();
    let header = block(&module, "loop");
    let entry = block(&module, "entry");
    let function = module.block(header).unwrap().parent;
    let other = module.add_function("other");
    let other_block = module.append_block(other, None).unwrap();
    let foreign = llvm_parse::parse_module(MERGE).unwrap();
    let info = module.loop_info(function).unwrap();
    assert_eq!(info.is_lcssa_form(entry), Ok(None));
    assert_eq!(
        info.is_lcssa_form(other_block),
        Err(llparse::llvm_ir::IrError::CrossFunction)
    );
    assert_eq!(
        info.is_lcssa_form(block(&foreign, "loop")),
        Err(llparse::llvm_ir::IrError::ForeignHandle)
    );
}
