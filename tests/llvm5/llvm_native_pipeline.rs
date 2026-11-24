use llparse::llvm_ir::{BlockId, DataLayout, FunctionId, IrError, Module};
use llparse::llvm_passes::{
    GepPreparationError, LoopStageOutcome, run_lsr_stages, x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};
fn function(module: &Module) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0
}
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn layout() -> DataLayout {
    x86_default_data_layout().clone()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn basic_and_sequential_countdowns_have_precise_per_loop_reports_and_repeat_noops() {
    for (source, count) in [
        (include_str!("../fixtures/strength_reduce_countdown.ll"), 1),
        (
            include_str!("../fixtures/strength_reduce_branching_countdown.ll"),
            1,
        ),
        (
            include_str!("../fixtures/strength_reduce_branching_two_block_countdown.ll"),
            1,
        ),
        (
            include_str!("../fixtures/strength_reduce_sequential_countdowns.ll"),
            2,
        ),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
        assert_eq!(report.loops.len(), count);
        assert!(!report.gep_lowered);
        assert!(report.changed());
        for entry in report.loops {
            assert_eq!(entry.outcome, LoopStageOutcome::Reduced);
            assert!(entry.countdown_reduced);
            assert!(!entry.scaled_address_reduced);
        }
        let printed = stable(&module);
        assert!(!run_lsr_stages(&mut module, f, &layout()).unwrap().changed());
        assert_eq!(stable(&module), printed);
    }
}

#[test]
fn escaping_loads_are_prepared_lowered_reduced_and_cleaned_in_one_context() {
    let mut module = llvm_parse::parse_module(include_str!(
        "../fixtures/strength_reduce_branching_scaled_load.ll"
    ))
    .unwrap();
    let f = function(&module);
    let header = block(&module, "loop");
    let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
    assert!(report.gep_lowered);
    assert_eq!(report.loops.len(), 1);
    let entry = &report.loops[0];
    assert_eq!(entry.header, header);
    assert_eq!(entry.outcome, LoopStageOutcome::Reduced);
    assert_eq!(entry.added_blocks.len(), 1);
    assert_eq!(entry.temporary_phis, 1);
    assert_eq!(entry.removed_phis, 1);
    assert!(!entry.countdown_reduced);
    assert!(entry.scaled_address_reduced);
    stable(&module);
    let printed = stable(&module);
    let repeat = run_lsr_stages(&mut module, f, &layout()).unwrap();
    assert!(repeat.changed()); // Temporary exit PHIs were constructed/removed.
    assert!(!repeat.loops[0].scaled_address_reduced);
    assert_eq!(repeat.loops[0].temporary_phis, 1);
    assert_eq!(repeat.loops[0].removed_phis, 1);
    assert_eq!(stable(&module), printed);
}

#[test]
fn reductions_are_scoped_to_the_reported_loop() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/native_lsr_mixed_loops.ll")).unwrap();
    let f = function(&module);
    let counter = block(&module, "counter");
    let address = block(&module, "address");
    let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
    assert_eq!(report.loops.len(), 2);
    let count = report.loops.iter().find(|r| r.header == counter).unwrap();
    let scale = report.loops.iter().find(|r| r.header == address).unwrap();
    assert!(count.countdown_reduced && !count.scaled_address_reduced);
    assert!(scale.scaled_address_reduced && !scale.countdown_reduced);
    stable(&module);
}

#[test]
fn loop_free_geps_are_unchanged_and_prepared_only_is_explicit() {
    for (source, loops) in [
        (
            "define ptr @f(ptr %p, i64 %n) {\nentry:\n %a = getelementptr i32, ptr %p, i64 %n\n ret ptr %a\n}\n",
            0,
        ),
        (
            "define void @f(i1 %c) {\nentry:\n br label %loop\nloop:\n br i1 %c, label %loop, label %exit\nexit:\n ret void\n}\n",
            1,
        ),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let before = stable(&module);
        let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
        assert_eq!(report.loops.len(), loops);
        assert!(!report.changed());
        if loops != 0 {
            assert_eq!(report.loops[0].outcome, LoopStageOutcome::PreparedOnly);
        }
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn unsupported_preparation_and_supported_noops_have_explicit_reports() {
    let merge = "define i32 @f(i32 %which) {\nentry:\n br label %loop\nloop:\n %i = phi i32 [0, %entry], [%next, %loop]\n %next = add i32 %i, 1\n switch i32 %which, label %loop [i32 0, label %a i32 1, label %b]\na:\n br label %join\nb:\n br label %join\njoin:\n ret i32 %next\n}\n";
    for (source, outcome) in [
        (
            include_str!("../fixtures/loop_simplify_unsupported_exit.ll"),
            LoopStageOutcome::UnsupportedPreparation,
        ),
        (
            "declare token @llvm.test.token()\ndeclare void @llvm.test.use(token)\ndefine void @f(i1 %c) {\nentry:\n br label %loop\nloop:\n %t = call token @llvm.test.token()\n br i1 %c, label %loop, label %exit\nexit:\n call void @llvm.test.use(token %t)\n ret void\n}\n",
            LoopStageOutcome::PreparedOnly,
        ),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let before = stable(&module);
        let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
        assert_eq!(report.loops.len(), 1);
        assert_eq!(report.loops[0].outcome, outcome);
        assert!(!report.changed());
        assert_eq!(stable(&module), before);
    }
    let mut module = llvm_parse::parse_module(merge).unwrap();
    let f = function(&module);
    let before = stable(&module);
    let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
    // `%next` is read behind the join of two exits: as in Python, LCSSA declines there.
    assert_eq!(report.loops[0].outcome, LoopStageOutcome::UnsupportedLcssa);
    assert_eq!(report.loops[0].temporary_phis, 0);
    assert_eq!(report.loops[0].removed_phis, 0);
    assert_eq!(stable(&module), before);
}

#[test]
fn traversal_selects_innermost_loops_and_checks_function_ownership() {
    let source = "define void @f(i1 %c) {\nentry:\n br label %outer\nouter:\n br label %inner\ninner:\n br i1 %c, label %inner, label %after\nafter:\n br i1 %c, label %outer, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let other = llvm_parse::parse_module(source).unwrap();
    let f = function(&module);
    let inner = block(&module, "inner");
    assert_eq!(
        run_lsr_stages(&mut module, function(&other), &layout()),
        Err(GepPreparationError::Ir(IrError::ForeignHandle))
    );
    let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
    assert_eq!(report.loops.len(), 1);
    assert_eq!(report.loops[0].header, inner);
    assert!(!report.changed());
    stable(&module);
}

#[test]
fn successful_preparation_and_declined_lcssa_are_reported_together() {
    let source = "define i32 @f(i1 %c, i32 %which) {\nentry:\n br i1 %c, label %left, label %right\nleft:\n br label %loop\nright:\n br label %loop\nloop:\n %i = phi i32 [0, %left], [1, %right], [%next, %loop]\n %next = add i32 %i, 1\n switch i32 %which, label %loop [i32 0, label %a i32 1, label %b]\na:\n br label %join\nb:\n br label %join\njoin:\n ret i32 %next\n}\n";
    let source = format!(
        "declare token @llvm.test.token()\ndeclare void @llvm.test.use(token)\n{}",
        source
            .replace(
                " %next = add",
                " %t = call token @llvm.test.token()\n %next = add"
            )
            .replace(
                " ret i32 %next",
                " call void @llvm.test.use(token %t)\n ret i32 %next"
            )
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let report = run_lsr_stages(&mut module, f, &layout()).unwrap();
    // The preheader stays; the merge behind two exits declines LCSSA as in Python.
    assert!(report.changed());
    assert_eq!(report.loops[0].outcome, LoopStageOutcome::UnsupportedLcssa);
    assert_eq!(report.loops[0].added_blocks.len(), 1);
    assert_eq!(report.loops[0].temporary_phis, 0);
    assert_eq!(report.loops[0].removed_phis, 0);
    let prepared = stable(&module);
    let repeat = run_lsr_stages(&mut module, f, &layout()).unwrap();
    assert!(!repeat.changed());
    assert_eq!(repeat.loops[0].outcome, LoopStageOutcome::UnsupportedLcssa);
    assert!(repeat.loops[0].added_blocks.is_empty());
    assert_eq!(repeat.loops[0].temporary_phis, 0);
    assert_eq!(repeat.loops[0].removed_phis, 0);
    assert_eq!(stable(&module), prepared);
}
