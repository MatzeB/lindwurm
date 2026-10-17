use llparse::llvm_ir::{DataLayout, FunctionId, IrError, Module};
use llparse::llvm_passes::{
    GepPreparationError, LoopStageOutcome, StrengthReduceError, X86_DEFAULT_DATA_LAYOUT,
    prepare_scalar_geps_with_layout, run_lsr_stages, x86_strength_reduce,
    x86_strength_reduce_with_layout,
};
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module) -> FunctionId {
    module.functions().find(|(_, f)| !f.declaration).unwrap().0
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

#[test]
fn primary_strength_reduction_accepts_only_native_handles_and_reports_reductions() {
    let mut module =
        llvm_parse::parse(include_str!("fixtures/strength_reduce_countdown.ll")).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let arguments = module.function(f).unwrap().arguments().to_vec();
    let result = x86_strength_reduce(&mut module, f).unwrap();
    assert!(result.changed());
    assert_eq!(result.loops.len(), 1);
    assert_eq!(result.loops[0].outcome, LoopStageOutcome::Reduced);
    assert!(result.loops[0].countdown_reduced);
    assert_eq!(module.function(f).unwrap().blocks(), blocks);
    assert_eq!(module.function(f).unwrap().arguments(), arguments);
    let output = stable(&module);
    assert!(!x86_strength_reduce(&mut module, f).unwrap().changed());
    assert_eq!(stable(&module), output);
}

#[test]
fn default_driver_respects_explicit_module_layout_and_matches_explicit_pipeline() {
    for prefix in ["", "target datalayout = \"e-p:32:32\"\n"] {
        let source = format!(
            "{prefix}{}",
            include_str!("fixtures/strength_reduce_scaled_address.ll")
        );
        let mut implicit = llvm_parse::parse(&source).unwrap();
        let f = function(&implicit);
        let layout =
            DataLayout::for_module_with_default(&implicit, X86_DEFAULT_DATA_LAYOUT).unwrap();
        let mut explicit = llvm_parse::parse(&source).unwrap();
        let ef = function(&explicit);
        let expected = run_lsr_stages(&mut explicit, ef, &layout).unwrap();
        let result = x86_strength_reduce(&mut implicit, f).unwrap();
        assert_eq!(result.changed(), expected.changed());
        let text = stable(&implicit);
        assert_eq!(text, stable(&explicit));
        if !prefix.is_empty() {
            assert!(text.contains("trunc i64 %i to i32"));
        }
    }
}

#[test]
fn prepared_only_loops_are_visible_in_the_primary_api_report() {
    let source = "define void @f() {\nentry:\n br label %loop\nloop:\n br label %loop\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let before = stable(&module);
    let result = x86_strength_reduce(&mut module, f).unwrap();
    assert!(!result.changed());
    assert_eq!(result.loops[0].outcome, LoopStageOutcome::PreparedOnly);
    assert_eq!(stable(&module), before);
}

#[test]
fn primary_gep_preparation_and_layout_driver_preserve_typed_errors_and_ownership() {
    let mut module = llvm_parse::parse("define void @f() {\nentry:\n ret void\n}\n").unwrap();
    let mut foreign = Module::new();
    let other = foreign
        .add_function_signature("other", llparse::llvm_ir::Type::Void, false, true)
        .unwrap();
    assert!(matches!(
        x86_strength_reduce(&mut module, other),
        Err(StrengthReduceError::Pipeline(GepPreparationError::Ir(_)))
    ));
    let layout = DataLayout::new(X86_DEFAULT_DATA_LAYOUT).unwrap();
    assert!(matches!(
        x86_strength_reduce_with_layout(&mut module, other, &layout),
        Err(GepPreparationError::Ir(_))
    ));
    let f = function(&module);
    assert_eq!(
        prepare_scalar_geps_with_layout(&mut module, f, &layout),
        Ok(false)
    );
    module.erase_function(f).unwrap();
    assert_eq!(
        x86_strength_reduce(&mut module, f),
        Err(StrengthReduceError::Pipeline(GepPreparationError::Ir(
            IrError::InvalidHandle
        )))
    );
    stable(&module);
}
