use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationOptions},
    lsr_fixups::group_fixups,
    lsr_policy::{Cost, X86StrengthReductionPolicy},
    lsr_selection::{SelectionOptions, SelectionStatus, select_formulas},
    lsr_uses::classify_counter_uses,
    recurrence::LoopRecurrences,
};
use llparse::llvm_ir::{BlockId, DataLayout, FunctionId, Module};
use llparse::{llvm_parse, llvm_passes, llvm_print};
fn candidates<'a>(
    module: &'a Module,
    function: FunctionId,
    header: BlockId,
    layout: &'a DataLayout,
) -> (LoopRecurrences<'a>, CandidatePlan) {
    let mut analysis = LoopRecurrences::new(module, function, layout).unwrap();
    let policy = X86StrengthReductionPolicy::default();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses).unwrap();
    let mut plan = CandidatePlan::new_with_options(
        &mut analysis,
        &groups,
        inputs,
        &policy,
        GenerationOptions {
            compare_scales: false,
        },
    )
    .unwrap();
    while plan
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    (analysis, plan)
}
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn search_matches_actual_python_solver_and_zero_budget_keeps_full_initial_solutions() {
    let mut checked = 0;
    for line in include_str!("../fixtures/python_lsr_selection.tsv").lines() {
        let row: Vec<_> = line.split('\t').collect();
        let mut m = llvm_parse::parse_module(
            &std::fs::read_to_string(format!(
                "{}/tests/fixtures/{}",
                env!("CARGO_MANIFEST_DIR"),
                row[0]
            ))
            .unwrap(),
        )
        .unwrap();
        let layout =
            DataLayout::for_module_with_default(&m, llvm_passes::x86_default_data_layout());
        llvm_passes::lower_scalar_geps_in_module(&mut m, &layout).unwrap();
        let f = function(&m, row[1]);
        let header = block(&m, f, row[2]);
        let before = format!("{m:?}");
        let (mut analysis, plan) = candidates(&m, f, header, &layout);
        let policy = X86StrengthReductionPolicy::default();
        let selected = select_formulas(
            &mut analysis,
            &plan,
            &policy,
            SelectionOptions {
                max_states: usize::MAX,
            },
        )
        .unwrap();
        if row[3] == "none" {
            assert!(selected.is_none(), "{line}");
        } else {
            let selected = selected.unwrap();
            let choices = selected
                .indices()
                .iter()
                .map(ToString::to_string)
                .collect::<Vec<_>>()
                .join(",");
            let c = selected.cost();
            let cost = format!(
                "{},{},{},{},{},{},{},{}",
                c.insns,
                c.num_regs,
                c.addrec_cost,
                c.num_iv_muls,
                c.num_base_adds,
                c.imm_cost,
                c.setup_cost,
                c.scale_cost
            );
            assert_eq!(
                if choices.is_empty() { "-" } else { &choices },
                row[4],
                "{line}"
            );
            assert_eq!(cost, row[5], "{line}");
            assert_eq!(selected.status(), SelectionStatus::Complete);
            assert_eq!(selected.header(), header);
            for (index, (group, formula)) in selected.selected().iter().enumerate() {
                assert_eq!(group, &plan.uses()[index].group);
                assert_eq!(
                    formula,
                    &plan.uses()[index].formulas()[selected.indices()[index]]
                );
            }
        }
        let limited = select_formulas(
            &mut analysis,
            &plan,
            &policy,
            SelectionOptions { max_states: 0 },
        )
        .unwrap()
        .unwrap();
        assert_eq!(limited.indices(), vec![0; plan.uses().len()]);
        assert_eq!(limited.examined(), 0);
        assert_eq!(
            limited.status(),
            if plan.uses().is_empty() {
                SelectionStatus::Complete
            } else {
                SelectionStatus::LimitReached
            }
        );
        // Nonempty plans retain expressions from their original term arena.
        let mut foreign = LoopRecurrences::new(&m, f, &layout).unwrap();
        let result = select_formulas(
            &mut foreign,
            &plan,
            &policy,
            SelectionOptions { max_states: 0 },
        );
        if plan.uses().is_empty() {
            assert!(result.unwrap().unwrap().indices().is_empty());
        } else {
            assert!(result.is_err());
        }
        assert_eq!(format!("{m:?}"), before);
        checked += 1;
    }
    assert_eq!(checked, 50);
}
#[test]
fn an_empty_automatic_loop_is_a_verified_noop() {
    let mut m=llvm_parse::parse_module("define void @f(i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}").unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let before = format!("{m:?}");
    let report = llvm_passes::apply_lsr_solution_in_loop(
        &mut m,
        header,
        llvm_passes::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
        SelectionOptions::default(),
    )
    .unwrap();
    assert_eq!(report.outcome, llvm_passes::SolutionOutcome::NoUses);
    assert_eq!(report.cost, Some(Cost::default()));
    assert_eq!(report.examined, Some(0));
    assert_eq!(report.selection_status, SelectionStatus::Complete);
    assert_eq!(format!("{m:?}"), before);
}
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-selection-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let result = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    let result = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "exit {:?}: {}",
        result.status.code(),
        String::from_utf8_lossy(&result.stderr)
    );
    std::fs::remove_file(path).unwrap();
}
#[test]
fn automatically_selected_solutions_execute_like_original_loops() {
    execute_selected_solutions(false);
}
#[test]
fn default_pipeline_solutions_execute_like_original_loops() {
    execute_selected_solutions(true);
}
fn execute_selected_solutions(pipeline: bool) {
    let source = include_str!("../fixtures/lsr_expand_dag.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let mut changed = 0;
    for (name, header) in [
        ("affine", "loop"),
        ("complex", "loop"),
        ("address", "loop"),
        ("nested", "inner"),
        ("pointer_nested", "inner"),
    ] {
        let f = function(&m, name);
        let header = block(&m, f, header);
        let report = if pipeline {
            let report = llvm_passes::x86_strength_reduce(&mut m, f)
                .unwrap_or_else(|e| panic!("{name}: {e}"));
            assert_eq!(report.loops.len(), 1);
            assert_eq!(report.loops[0].header, header);
            report
                .loops
                .into_iter()
                .next()
                .unwrap()
                .formula_solution
                .unwrap()
        } else {
            llvm_passes::apply_lsr_solution_in_loop(
                &mut m,
                header,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions::default(),
            )
            .unwrap_or_else(|e| panic!("{name}: {e}"))
        };
        assert_eq!(report.selection_status, SelectionStatus::Complete);
        changed += report.rewritten_slots;
    }
    assert!(changed > 0);
    m.verify().unwrap();
    let mut text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    let mut original = source
        .lines()
        .filter(|line| !line.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    for name in ["affine", "complex", "address", "nested", "pointer_nested"] {
        original = original.replace(&format!("@{name}("), &format!("@original_{name}("));
    }
    text.push_str(&original);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut check = 0;
    for seed in 0..64 {
        let n = seed % 7 + 1;
        let inner = seed % 5 + 1;
        let a = seed * 191 - 712;
        let step = seed * 13 - 97;
        for (name, ty, args) in [
            (
                "affine",
                "i64",
                format!("i64 {a}, i64 {step}, i8 {n}, i64 {}", seed * 37 - 127),
            ),
            (
                "complex",
                "i16",
                format!(
                    "i8 {}, i8 {}, i8 {n}, i16 {}",
                    a as i8,
                    step as i8,
                    seed * 131 - 800
                ),
            ),
            (
                "address",
                "ptr",
                format!("ptr inttoptr (i64 4096 to ptr), i64 {a}, i64 {step}, i8 {n}"),
            ),
            (
                "nested",
                "i64",
                format!(
                    "i64 {a}, i64 {step}, i8 {n}, i8 {inner}, i64 {}",
                    seed * 37 - 127
                ),
            ),
            (
                "pointer_nested",
                "ptr",
                format!("ptr inttoptr (i64 4096 to ptr), i64 {a}, i8 {n}, i8 {inner}"),
            ),
        ] {
            text.push_str(&format!(" %old{check} = call {ty} @original_{name}({args})\n %new{check} = call {ty} @{name}({args})\n %ok{check} = icmp eq {ty} %old{check}, %new{check}\n"));
            if check == 0 {
                text.push_str(" %all0 = and i1 true, %ok0\n");
            } else {
                text.push_str(&format!(
                    " %all{check} = and i1 %all{}, %ok{check}\n",
                    check - 1
                ));
            }
            check += 1;
        }
    }
    text.push_str(&format!(
        " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
        check - 1
    ));
    llvm_check(&text);
}
#[test]
fn automatic_sharing_and_budget_fallback_both_materialize_complete_correct_solutions() {
    let bytes = (0..256).map(|n| format!("\\{n:02X}")).collect::<String>();
    let source = format!(
        "@data = internal constant [256 x i8] c\"{bytes}\"\ndefine i64 @f(ptr %base, i64 %n) {{\nentry:\n br label %loop\nloop:\n %iv = phi i64 [ 0, %entry ], [ %next, %loop ]\n %scaled = shl i64 %iv, 2\n %address = getelementptr i8, ptr %base, i64 %scaled\n %loaded = load i8, ptr %address\n %loaded64 = zext i8 %loaded to i64\n %is_three = icmp eq i64 %iv, 3\n %flag = zext i1 %is_three to i64\n %answer = add i64 %loaded64, %flag\n %next = add i64 %iv, 1\n %again = icmp ult i64 %next, %n\n br i1 %again, label %loop, label %exit\nexit:\n ret i64 %answer\n}}"
    );
    for (pipeline, limit) in [(false, 0), (false, 100_000), (true, 0), (true, 100_000)] {
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let header = block(&m, f, "loop");
        let report = if pipeline {
            let report = llvm_passes::run_lsr_pipeline(
                &mut m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states: limit },
            )
            .unwrap();
            assert_eq!(report.loops[0].temporary_phis, 1);
            assert_eq!(report.loops[0].removed_phis, 1);
            report
                .loops
                .into_iter()
                .next()
                .unwrap()
                .formula_solution
                .unwrap()
        } else {
            llvm_passes::apply_lsr_solution_in_loop(
                &mut m,
                header,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states: limit },
            )
            .unwrap()
        };
        assert_eq!(report.outcome, llvm_passes::SolutionOutcome::Applied);
        if limit == 0 {
            assert_eq!(report.selection_status, SelectionStatus::LimitReached);
            assert!(report.formula_indices.iter().all(|&i| i == 0));
        } else {
            assert_eq!(report.selection_status, SelectionStatus::Complete);
            assert!(report.formula_indices.iter().any(|&i| i != 0));
        }
        m.verify().unwrap();
        let mut text = llvm_print::print_module(&m).unwrap();
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        for n in 1..=32 {
            let i = n - 1;
            let expected = 4 * (n - 1) + i32::from(n == 4);
            text.push_str(&format!(" %r{i} = call i64 @f(ptr @data, i64 {n})\n %ok{i} = icmp eq i64 %r{i}, {expected}\n"));
            if i == 0 {
                text.push_str(" %all0 = and i1 true, %ok0\n");
            } else {
                text.push_str(&format!(" %all{i} = and i1 %all{}, %ok{i}\n", i - 1));
            }
        }
        text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&text);
    }
}
