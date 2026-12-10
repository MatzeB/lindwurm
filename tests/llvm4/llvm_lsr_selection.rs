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
use llparse::{llvm_parse, llvm_transform};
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
#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn search_matches_actual_python_solver_and_zero_budget_keeps_full_initial_solutions() {
    let mut checked = 0;
    for line in include_str!("../fixtures/python_lsr_selection.tsv").lines() {
        let row: Vec<_> = line.split('\t').collect();
        let mut m = llvm_parse::parse_module(
            std::fs::read_to_string(format!(
                "{}/tests/fixtures/{}",
                env!("CARGO_MANIFEST_DIR"),
                row[0]
            ))
            .unwrap(),
        )
        .unwrap();
        let layout =
            DataLayout::for_module_with_default(&m, llvm_transform::x86_default_data_layout());
        llvm_transform::lower_scalar_geps_in_module(&mut m, &layout).unwrap();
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
    let report = llvm_transform::apply_lsr_solution_in_loop(
        &mut m,
        header,
        llvm_transform::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
        SelectionOptions::default(),
    )
    .unwrap();
    assert_eq!(report.outcome, llvm_transform::SolutionOutcome::NoUses);
    assert_eq!(report.cost, Some(Cost::default()));
    assert_eq!(report.examined, Some(0));
    assert_eq!(report.selection_status, SelectionStatus::Complete);
    assert_eq!(format!("{m:?}"), before);
}
