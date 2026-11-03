use llparse::llvm_ir::{DataLayout, FunctionId, IrError, Module, Type};
use llparse::llvm_passes::{
    GepPreparationError, LoopStageOutcome, StrengthReduceError, prepare_scalar_geps_with_layout,
    run_lsr_pipeline, x86_default_data_layout, x86_strength_reduce,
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
        llvm_parse::parse(include_str!("../fixtures/strength_reduce_countdown.ll")).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let arguments = module.function(f).unwrap().arguments().to_vec();
    let result = x86_strength_reduce(&mut module, f).unwrap();
    assert!(result.changed());
    assert_eq!(result.loops.len(), 1);
    assert_eq!(result.loops[0].outcome, LoopStageOutcome::Reduced);
    assert!(result.loops[0].formula_solution.is_some());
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
            include_str!("../fixtures/strength_reduce_scaled_address.ll")
        );
        let mut implicit = llvm_parse::parse(&source).unwrap();
        let f = function(&implicit);
        let layout = DataLayout::for_module_with_default(&implicit, x86_default_data_layout());
        let mut explicit = llvm_parse::parse(&source).unwrap();
        let ef = function(&explicit);
        let expected = run_lsr_pipeline(
            &mut explicit,
            ef,
            &layout,
            &llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy::default(),
            llparse::llvm_analysis::lsr_selection::SelectionOptions::default(),
        )
        .unwrap();
        let before = stable(&implicit);
        let result = x86_strength_reduce(&mut implicit, f).unwrap();
        if prefix.is_empty() {
            assert_eq!(result.changed(), expected.changed());
            assert_eq!(stable(&implicit), stable(&explicit));
        } else {
            // As in Python, the primary driver leaves narrow-index layouts
            // for the layout-aware MIR GEP rewrite.
            assert!(!result.changed());
            assert_eq!(stable(&implicit), before);
        }
        if !prefix.is_empty() {
            let mut checked = 0;
            for &block in explicit.function(ef).unwrap().blocks() {
                for &id in explicit.block(block).unwrap().instructions() {
                    if let Some(gep) = explicit.instruction(id).unwrap().gep_operands() {
                        for &slot in gep.indices {
                            let value = explicit.operand(slot).unwrap().value.unwrap();
                            assert_eq!(explicit.value(value).unwrap().ty, Type::Integer(32));
                            checked += 1;
                        }
                    }
                }
            }
            assert!(checked > 0);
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
    let layout = x86_default_data_layout().clone();
    assert!(matches!(
        x86_strength_reduce_with_layout(&mut module, other, &layout),
        Err(StrengthReduceError::Pipeline(GepPreparationError::Ir(_)))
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

#[test]
fn general_application_errors_keep_their_cause_and_leave_verified_preparation() {
    let source = "define i1 @f() {\nentry:\n br label %loop\nloop:\n %iv = phi i8 [0, %entry], [%next, %loop]\n %test = icmp samesign eq i8 %iv, 42\n %next = add i8 %iv, 1\n %again = icmp ult i8 %next, 8\n br i1 %again, label %loop, label %exit\nexit:\n ret i1 %test\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module);
    let compare = module
        .values()
        .find(|(id, _)| module.name(*id).unwrap() == Some("test"))
        .unwrap()
        .0;
    let llparse::llvm_ir::ValueKind::Instruction(compare) = module.value(compare).unwrap().kind
    else {
        panic!("expected instruction")
    };
    let properties = module.instruction(compare).unwrap().data().clone();
    let operands = module
        .instruction(compare)
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value)
        .collect::<Vec<_>>();
    let error = x86_strength_reduce(&mut module, f).unwrap_err();
    assert_eq!(
        error,
        StrengthReduceError::Solution(llparse::llvm_passes::LsrSolutionError::Application(
            llparse::llvm_passes::lsr_expand::ApplicationError::UnsupportedComparePromise
        ))
    );
    assert_eq!(module.instruction(compare).unwrap().data(), &properties);
    assert_eq!(
        module
            .instruction(compare)
            .unwrap()
            .operands()
            .iter()
            .map(|&slot| module.operand(slot).unwrap().value)
            .collect::<Vec<_>>(),
        operands
    );
    stable(&module);
}
