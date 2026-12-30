//! The guarantees established on generic MIR survive until selection.
use super::*;
use crate::isel::phases::{GenericPhase::*, PHASES, phase_by_pass};

fn transfer(text: &str) -> mir::Module {
    let llvm = llvm_parse::parse_module(text).unwrap();
    let mut module = mir::Module::new(mir::MIRTarget {
        triple: "x86_64-unknown-linux-gnu".into(),
        data_layout: "e-p:64:64".into(),
    });
    let function = llvm.functions().next().unwrap().0;
    llvm2mir::llvm2mir(
        &llvm,
        &ValuePrinter::new(&llvm).unwrap(),
        function,
        &mut module,
        &TransferOptions::default(),
    )
    .unwrap();
    module.data = Some(llvm);
    module
}

fn stage(name: &str) -> usize {
    STAGES
        .iter()
        .position(|&stage| stage == resolve_stage(name).unwrap())
        .unwrap()
}

#[test]
fn each_phase_names_one_stage_in_pipeline_order() {
    assert_eq!(
        STAGES
            .into_iter()
            .filter_map(phase_by_pass)
            .collect::<Vec<_>>(),
        PHASES
    );
}

#[test]
fn milestones_even_without_rewrites() {
    let mut module = transfer("define void @f() { ret void }");
    assert_eq!(module.functions[0].generic_phase.get(), Some(Transferred));
    let mut run = |pass: &str| {
        run_stage(
            stage(pass),
            &mut module,
            0,
            &Default::default(),
            &mut Default::default(),
        )
    };
    for (pass, actual, required) in [
        ("legalize_x86_vectors", Transferred, AggregatesSplit),
        ("lower_wide_integers", AggregatesSplit, VectorPieces),
        ("legalize_scalar_types", VectorPieces, WideIntegersLowered),
        (
            "x86_select_instructions",
            WideIntegersLowered,
            ScalarCarriers,
        ),
        ("split_aggregates", ScalarCarriers, Transferred),
    ] {
        assert_eq!(
            run(pass).unwrap_err().to_string(),
            format!(
                "@f: {pass} in phase {} requires phase {} established by {}",
                actual.name(),
                required.name(),
                required.pass()
            )
        );
        if required != Transferred {
            run(required.pass()).unwrap();
        }
        if required == AggregatesSplit {
            run(required.pass()).unwrap();
        }
    }
}

#[test]
fn reintroduced_type() {
    for (phase, ty) in [
        (AggregatesSplit, "{i32}"),
        (VectorPieces, "<32 x i32>"),
        (WideIntegersLowered, "i128"),
        (ScalarCarriers, "i32"),
    ] {
        let m = transfer(&format!(
            "define {ty} @f({ty} %x) {{ %v = freeze {ty} %x ret {ty} %v }}"
        ));
        let f = &m.functions[0];
        f.generic_phase.set(Some(phase));
        assert!(f.verify_light(&m.contexts[0]).is_empty());
        let errors = m.verify();
        assert!(
            errors.iter().any(|e| e
                .context
                .contains(&format!("g.freeze in phase {}", phase.name()))
                && e.message.contains(phase.pass())),
            "{errors:?}"
        );
    }
}

#[test]
fn wide_bitcast_and_wide_boundaries() {
    let m =
        transfer("define i128 @f(<4 x i32> %x) { %v = bitcast <4 x i32> %x to i128 ret i128 %v }");
    m.functions[0].generic_phase.set(Some(VectorPieces));
    assert!(
        m.verify()
            .iter()
            .any(|e| e.context.contains("g.bitcast in phase VECTOR_PIECES")
                && e.message.contains("legalize_x86_vectors"))
    );
    for (opcode, body) in [
        ("undef", "ret i128 undef"),
        ("poison", "ret i128 poison"),
        ("load", "%v = load i128, ptr null ret i128 %v"),
    ] {
        let m = transfer(&format!("define i128 @f() {{ {body} }}"));
        let phase = &m.functions[0].generic_phase;
        phase.set(None);
        assert!(m.verify().is_empty());
        phase.set(Some(ScalarCarriers));
        let errors = m.verify();
        assert!(
            errors.iter().any(|e| e
                .context
                .contains(&format!("g.{opcode} in phase SCALAR_CARRIERS"))
                && e.message.contains("lower_wide_integers")),
            "{errors:?}"
        );
    }
}

#[test]
fn resume_recovers_phase() {
    let mut opts = Options::default();
    parse_selection(&["--stop-after=llvm2mir".into()], &mut opts.selection).unwrap();
    let text = compile_llvm(
        "define i128 @f(i128 %x) { %y = add i128 %x, 7 ret i128 %y }",
        &opts,
    )
    .unwrap();
    assert_eq!(
        crate::mir_parse::parse_file(&text).unwrap().functions[0]
            .generic_phase
            .get(),
        None
    );
    for option in [
        "--start-before=legalize_scalar_types",
        "--start-after=lower_wide_integers",
    ] {
        let mut opts = Options::default();
        parse_selection(&[option.into()], &mut opts.selection).unwrap();
        let error = run_mir(&text, &opts).unwrap_err().to_string();
        assert!(error.contains("g.add in phase WIDE_INTEGERS_LOWERED: wide integer computation after lower_wide_integers"),"{error}");
    }
}

#[test]
fn reparse_and_selection_input() {
    let mut m = transfer("define void @f() { ret void }");
    m.functions[0].generic_phase.set(Some(AggregatesSplit));
    maybe_reparse(&mut m, 0, stage("split_aggregates")).unwrap();
    assert_eq!(m.functions[0].generic_phase.get(), Some(AggregatesSplit));
    m.functions[0].generic_phase.set(Some(ScalarCarriers));
    crate::isel::generic_build::build_iconst(
        &mut m.contexts[0],
        &m.functions[0],
        mir::LlvmType::Integer(32),
        123,
    );
    let error = check_selection_input(&m, 0, Verification::Allocation)
        .unwrap_err()
        .to_string();
    assert!(error.starts_with("Generic phase check failed before selection:"));
    assert!(
        error.contains("g.iconst in phase SCALAR_CARRIERS"),
        "{error}"
    );
}

#[test]
fn carriers_follow_the_capture_layout() {
    let mut m = transfer("define ptr @f(ptr %x) { ret ptr %x }");
    m.functions[0].generic_phase.set(Some(ScalarCarriers));
    assert!(
        m.verify()
            .iter()
            .any(|e| e.message.contains("expected 64-bit carrier"))
    );
    m.target.data_layout = "e-p:32:32".into();
    assert!(m.verify().is_empty());
}

#[test]
fn verification_zero_skips_the_walk_but_not_the_phase_order() {
    let mut m = transfer("define i32 @f(i32 %x) { ret i32 %x }");
    m.functions[0].generic_phase.set(Some(ScalarCarriers));
    let disabled = Verification::choose(None, Some("0"), true);
    assert!(check_selection_input(&m, 0, Verification::Boundaries).is_err());
    check_selection_input(&m, 0, disabled).unwrap();
    m.functions[0].generic_phase.set(Some(Transferred));
    assert!(
        crate::x86::vector_legalize::legalize_x86_vectors(&mut m, 0)
            .unwrap_err()
            .contains("requires phase AGGREGATES_SPLIT")
    );
    assert!(
        crate::x86::select::select_x86_instructions(&mut m, 0, &Default::default())
            .unwrap_err()
            .contains("requires phase SCALAR_CARRIERS")
    );
}

#[test]
fn reparse_only_restores_the_plan_between_planning_and_selection() {
    let plan = stage("plan_x86_abi");
    let select = stage("x86_select_instructions");
    for index in 0..STAGES.len() {
        assert_eq!(needs_abi_plan(index + 1), (plan..select).contains(&index));
    }
    // Selected MIR can still have generic state joins.
    let source = "define i64 @f(ptr %p, ptr %q) {
      %a = load i64, ptr %p
      %b = load i64, ptr %q
      %s = add i64 %a, %b
      ret i64 %s
    }";
    let mut options = Options::default();
    options.selection.reparse_after = Some(vec!["all".into()]);
    options.selection.stop_after = Some("x86_select_instructions".into());
    let text = compile_llvm(source, &options).unwrap().into_utf8().unwrap();
    assert!(text.contains("g.state_join"), "{text}");
}
