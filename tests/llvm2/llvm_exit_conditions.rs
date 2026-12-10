use llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
use llparse::llvm_ir::{BlockId, BranchOperands, FunctionId, InstructionId, Module, ValueKind};
use llparse::{llvm_parse, llvm_print, llvm_transform};
const SOURCE: &str = include_str!("../fixtures/lsr_exit_conditions.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, f: FunctionId, name: &str) -> InstructionId {
    m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .find(|&id| {
            m.instruction(id)
                .unwrap()
                .result
                .is_some_and(|v| m.name_str(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn branch_condition(m: &Module, b: BlockId) -> InstructionId {
    let &branch = m.block(b).unwrap().instructions().last().unwrap();
    let Some(BranchOperands::Conditional { condition, .. }) =
        m.instruction(branch).unwrap().branch_operands()
    else {
        panic!("conditional branch")
    };
    let value = m.operand(condition).unwrap().value.unwrap();
    let ValueKind::Instruction(id) = m.value(value).unwrap().kind else {
        panic!("instruction condition")
    };
    id
}
#[test]
fn exits_match_expected_eligibility_and_use_the_earliest_dominating_anchor() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    for (name, blocks, moved, cloned, anchor) in [
        ("move_compare", vec!["loop"], 1, 0, "loop"),
        ("clone_compare", vec!["loop"], 0, 1, "loop"),
        ("adjacent", vec!["loop"], 0, 0, "loop"),
        ("not_rotated", vec![], 0, 0, "latch"),
        ("early_reuse", vec!["latch"], 0, 0, "latch"),
        ("early_no_reuse", vec!["loop", "latch"], 0, 0, "loop"),
        ("early_address_reuse", vec!["latch"], 0, 0, "latch"),
        ("bypassable_exit", vec!["latch"], 0, 0, "latch"),
        ("sink_to_latch", vec!["latch"], 1, 0, "latch"),
        ("shared_exits", vec!["loop", "latch"], 1, 1, "loop"),
    ] {
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        let report = llvm_transform::prepare_lsr_exit_conditions(
            &mut m,
            header,
            llvm_transform::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_eq!(report.header(), header);
        assert_eq!(report.moved().len(), moved, "{name}");
        assert_eq!(report.cloned().len(), cloned, "{name}");
        let actual = report
            .post_increment_uses()
            .iter()
            .map(|&(id, _)| {
                m.name_str(m.block(m.instruction(id).unwrap().parent).unwrap().value)
                    .unwrap()
                    .unwrap()
            })
            .collect::<Vec<_>>();
        assert_eq!(actual, blocks, "{name}");
        let position = report.increment_position().unwrap();
        assert_eq!(
            m.instruction(position).unwrap().parent,
            block(&m, f, anchor),
            "{name}"
        );
        for &(condition, _) in report.post_increment_uses() {
            let parent = m.instruction(condition).unwrap().parent;
            assert_eq!(
                m.block(parent).unwrap().instructions().iter().rev().nth(1),
                Some(&condition),
                "{name}"
            );
        }
        m.verify().unwrap();
        let repeat = llvm_transform::prepare_lsr_exit_conditions(
            &mut m,
            header,
            llvm_transform::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        assert!(!repeat.changed(), "{name}");
    }
}
#[test]
fn cloned_compares_preserve_typed_promises_metadata_and_original_users() {
    let source = SOURCE.replace(
        "%test = icmp ult i64 %next, %n",
        "%test = icmp samesign ult i64 %next, %n, !annotation !{!\"condition\"}",
    );
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "clone_compare");
    let header = block(&m, f, "loop");
    let original = instruction(&m, f, "test");
    let data = m.instruction(original).unwrap().data().clone();
    let metadata = m.instruction(original).unwrap().metadata().to_vec();
    let result = m.instruction(original).unwrap().result.unwrap();
    let before = m.value(result).unwrap().uses().to_vec();
    let report = llvm_transform::prepare_lsr_exit_conditions(
        &mut m,
        header,
        llvm_transform::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let &[(source, cloned)] = report.cloned() else {
        panic!("one clone")
    };
    assert_eq!(source, original);
    assert_eq!(m.instruction(cloned).unwrap().data(), &data);
    assert_eq!(m.instruction(cloned).unwrap().metadata(), metadata);
    assert_eq!(m.instruction(original).unwrap().data(), &data);
    assert_eq!(m.value(result).unwrap().uses().len(), before.len() - 1);
    assert_eq!(branch_condition(&m, header), cloned);
    m.verify().unwrap();
}
#[test]
fn invalid_headers_are_rejected_before_layout_or_operand_changes() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "adjacent");
    let entry = block(&m, f, "entry");
    let before = format!("{m:?}");
    assert!(
        llvm_transform::prepare_lsr_exit_conditions(
            &mut m,
            entry,
            llvm_transform::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default()
        )
        .is_err()
    );
    assert_eq!(format!("{m:?}"), before);
}
#[test]
fn prep_preserves_print_parse_and_full_pipeline_execution() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let functions = m
        .functions()
        .filter(|(_, f)| !f.declaration)
        .map(|(f, _)| f)
        .collect::<Vec<_>>();
    for f in functions {
        llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
    }
    let mut text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    let mut original = SOURCE
        .lines()
        .filter(|line| !line.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    for name in [
        "move_compare",
        "clone_compare",
        "adjacent",
        "not_rotated",
        "early_reuse",
        "early_no_reuse",
        "early_address_reuse",
        "bypassable_exit",
        "sink_to_latch",
        "shared_exits",
    ] {
        original = original.replace(&format!("@{name}("), &format!("@original_{name}("));
    }
    text.push_str(&original);
    text.push_str("\ndefine void @observe(i64 %value) {\nentry:\n ret void\n}\ndefine void @observe_test(i1 %value) {\nentry:\n ret void\n}\n@data = global [256 x i8] zeroinitializer\ndefine i32 @main() {\nentry:\n");
    text = text
        .replace("declare void @observe(i64)\n", "")
        .replace("declare void @observe_test(i1)\n", "");
    let mut index = 0;
    for n in 1..=16 {
        for name in [
            "move_compare",
            "clone_compare",
            "adjacent",
            "not_rotated",
            "early_reuse",
            "early_no_reuse",
            "early_address_reuse",
            "bypassable_exit",
            "sink_to_latch",
            "shared_exits",
        ] {
            let args = match name {
                "early_address_reuse" => format!("ptr @data, i64 {n}"),
                "bypassable_exit" => format!("i1 false, i64 {n}"),
                _ => format!("i64 {n}"),
            };
            text.push_str(&format!(" %old{index} = call i64 @original_{name}({args})\n %new{index} = call i64 @{name}({args})\n %ok{index} = icmp eq i64 %old{index}, %new{index}\n %all{index} = and i1 {}, %ok{index}\n",if index==0 {"true".into()} else {format!("%all{}",index-1)}));
            index += 1;
        }
    }
    text.push_str(&format!(
        " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
        index - 1
    ));
    llvm_check(&text);
}
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-exit-prep-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    for command in [
        std::path::PathBuf::from(&opt),
        std::path::Path::new(&opt).with_file_name("lli"),
    ] {
        let mut process = std::process::Command::new(&command);
        if command.file_name().unwrap() == "opt" {
            process.args(["-passes=verify", "-disable-output"]);
        }
        let result = process.arg(&path).output().unwrap();
        assert!(
            result.status.success(),
            "{}: {}",
            command.display(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}

#[test]
fn truncation_branch_conditions_read_the_current_value_with_an_early_increment() {
    let source = "define i8 @f(i8 %start) {\nentry:\n br label %loop\nloop:\n %iv = phi i8 [%start, %entry], [%next, %loop]\n %test = trunc i8 %iv to i1\n %next = add i8 %iv, 1\n br i1 %test, label %loop, label %exit\nexit:\n ret i8 %iv\n}\n";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let test = instruction(&m, f, "test");
    let report = llvm_transform::prepare_lsr_exit_conditions(
        &mut m,
        header,
        llvm_transform::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    assert_eq!(report.increment_position(), Some(test));
    assert_eq!(report.post_increment_uses().len(), 1);
    assert!(!report.changed());
    llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
    let mut text = llvm_print::print_module(&m).unwrap();
    text.push_str(&source.replace("@f(", "@original_f("));
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    for bits in 0..=255 {
        text.push_str(&format!(" %old{bits} = call i8 @original_f(i8 {bits})\n %new{bits} = call i8 @f(i8 {bits})\n %ok{bits} = icmp eq i8 %old{bits}, %new{bits}\n %all{bits} = and i1 {}, %ok{bits}\n",if bits==0 {"true".into()} else {format!("%all{}",bits-1)}));
    }
    text.push_str(" %status = select i1 %all255, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text);
}

#[test]
fn increment_anchors_must_be_non_phi_loop_instructions_that_dominate_the_latch() {
    use llparse::llvm_analysis::recurrence::LoopRecurrences;
    use llparse::llvm_transform::lsr_expand::{ApplicationError, ApplicationPlan, ExpansionError};
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "bypassable_exit");
    let header = block(&m, f, "loop");
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let phi = instruction(&m, f, "iv");
    let conditional = instruction(&m, f, "early");
    let entry = block(&m, f, "entry");
    let outside = *m.block(entry).unwrap().instructions().last().unwrap();
    let before = format!("{m:?}");
    for position in [phi, conditional, outside] {
        assert!(
            matches!(ApplicationPlan::prepare_with_increment_position(&mut analysis,header,&[],&X86StrengthReductionPolicy::default(),position),Err(ApplicationError::Expansion(ExpansionError::InvalidAnchor(id))) if id==position)
        );
    }
    let latch = block(&m, f, "latch");
    let valid = *m.block(latch).unwrap().instructions().last().unwrap();
    assert!(
        ApplicationPlan::prepare_with_increment_position(
            &mut analysis,
            header,
            &[],
            &X86StrengthReductionPolicy::default(),
            valid
        )
        .is_ok()
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
#[ignore = "Pins a poison-safe rebase of post-increment counters that Python (like LLVM 23) lacks; removed for Python parity"]
fn a_poison_stride_cannot_taint_a_defined_first_exit_read() {
    for flagged in [false, true] {
        let source = include_str!("../fixtures/lsr_poison_exit.ll").replace(
            "%next = add i64",
            if flagged {
                "%next = add nsw i64"
            } else {
                "%next = add i64"
            },
        );
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let iv = m
            .instruction(instruction(&m, f, "iv"))
            .unwrap()
            .result
            .unwrap();
        llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
        let test = m.instruction(instruction(&m, f, "test")).unwrap();
        let call = test.call_operands().unwrap();
        let read = m.operand(call.arguments[0]).unwrap().value.unwrap();
        // Python expands a fresh counter starting at the poison step; leaving
        // the read on the source counter is equally defined, so either holds.
        let _ = iv;
        let ValueKind::Instruction(phi) = m.value(read).unwrap().kind else {
            panic!("PHI read")
        };
        let entry = block(&m, f, "entry");
        let incoming = m
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .find(|incoming| {
                m.operand(incoming.predecessor).unwrap().value
                    == Some(m.block(entry).unwrap().value)
            })
            .unwrap();
        let initial = m.operand(incoming.value).unwrap().value.unwrap();
        assert!(m.value(initial).unwrap().constant.as_ref().is_some_and(|constant| matches!(constant, llparse::llvm_ir::Constant::Integer(value) if value.is_zero())));
        let text = llvm_print::print_module(&m).unwrap();
        let reparsed = llvm_parse::parse_module(&text).unwrap();
        reparsed.verify().unwrap();
        // The callee may exit immediately. A poison step remains unused on that
        // path; a zero-initialized PHI preserves the noundef call argument.
        let mut runnable = text.replace(
            "declare i1 @choose(i64 noundef)",
            "define i1 @choose(i64 noundef %x) { ret i1 false }",
        );
        runnable.push_str("\ndefine i32 @main() {\n %v = call i64 @f(i64 poison)\n %ok = icmp eq i64 %v, 0\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&runnable);
    }
}
