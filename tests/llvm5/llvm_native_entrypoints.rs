use llparse::llvm_ir::{FunctionId, IrError, Module};
use llparse::llvm_transform::{
    GepPreparationError, StrengthReduceError, prepare_scalar_geps_with_layout,
    x86_default_data_layout, x86_strength_reduce, x86_strength_reduce_with_layout,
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
        StrengthReduceError::Solution(llparse::llvm_transform::LsrSolutionError::Application(
            llparse::llvm_transform::lsr_expand::ApplicationError::UnsupportedComparePromise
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
