//! Python's unit tests of the shared analyses: `test/unit/test_known_bits_phi_cycles.py` and
//! the simplifier parts of `test/unit/test_call_kinds.py`.
use super::constant_range::{ConstantRange, annotated_range};
use super::context::{SimplifyState, Term};
use super::value_tracking::{is_known_nonzero, is_noalias_call};
use crate::ir::ValueProducer;
use crate::isel::generic_analysis::known_bits::{MAX_DEPTH, known_bits, num_sign_bits};
use crate::isel::generic_simplify::SimplifyEnv;
use crate::isel::llvm2mir::{self, Options};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::llvm_ir::{DataLayout, Module as LlvmModule};
use crate::llvm_parse;
use crate::llvm_print::ValuePrinter;
use crate::mir::{self, GenericOp};
use num_bigint::BigInt;

/// The LLVM module of `text` and the MIR of its `index`th defined function, with its context.
fn transfer(text: &str, index: usize) -> (LlvmModule, mir::Context, mir::MIFunction) {
    let llvm = llvm_parse::parse_module_with_options(
        text,
        llvm_parse::ParseOptions {
            llvm_intrinsic_attributes: false,
            python_declarations: true,
            python_constant_pooling: true,
            ..Default::default()
        },
    )
    .expect("a module");
    let function = llvm
        .functions()
        .filter(|(_, f)| !f.declaration)
        .map(|(id, _)| id)
        .nth(index)
        .expect("a defined function");
    let printer = ValuePrinter::new(&llvm).expect("a printer");
    let mut module = mir::Module::new(mir::MIRTarget {
        triple: "x86_64-unknown-linux-gnu".into(),
        data_layout: "e".into(),
    });
    llvm2mir::llvm2mir(&llvm, &printer, function, &mut module, &Options::default())
        .expect("a transfer");
    let mir_function = module.functions.pop().expect("the transferred function");
    let context = module
        .contexts
        .pop()
        .expect("the transferred function's context");
    (llvm, context, mir_function)
}

/// The result of the first operation `name` of the function.
fn first_result(context: &mir::Context, function: &mir::MIFunction, name: GenericOp) -> Term {
    for &block in function.blocks(context) {
        for &operation in context.block(block).operations() {
            if context.opcode(operation) == name.id() {
                return Term::Value(matchers::result_value(context, operation));
            }
        }
    }
    panic!("no {name:?}");
}

/// A PHI query consumes its last recursion level even when another PHI follows.
#[test]
fn mutually_recursive_phis_exhaust_the_query_budget() {
    let (llvm, context, function) = transfer(
        "
        define i64 @exchange(i64 %x, i64 %y, i32 %n) {
        entry:
          br label %loop
        loop:
          %a = phi i64 [ %x, %entry ], [ %b, %latch ]
          %b = phi i64 [ %y, %entry ], [ %a, %latch ]
          %i = phi i32 [ 0, %entry ], [ %next, %latch ]
          %next = add i32 %i, 1
          %more = icmp ult i32 %i, %n
          br i1 %more, label %latch, label %exit
        latch:
          br label %loop
        exit:
          ret i64 %a
        }
        ",
        0,
    );
    let (mut context, mut data) = (context, Some(llvm));
    let layout = DataLayout::for_module(data.as_ref().unwrap());
    let rewrite = RewriteContext::new(&mut context, &function, &mut data, ()).with_layout(layout);
    let env = SimplifyEnv::new(&function, rewrite.data.as_ref(), false);
    let state = SimplifyState::default();
    let sx = env.context(&rewrite, &state);
    let cx = sx.mir;
    let lp = *function
        .blocks(cx)
        .iter()
        .find(|&&b| cx.block(b).incoming().len() == 2)
        .expect("the loop");
    let arguments = cx.block(lp).arguments();
    let plain = crate::isel::generic_analysis::known_bits::Plain {
        mir: cx,
        function: Some(&function),
    };
    for &argument in &arguments[1..3] {
        assert!(matches!(cx.value(argument).owner, ValueProducer::Block(_)));
        for depth in 0..=MAX_DEPTH {
            for bits in [
                known_bits(&sx, &Term::Value(argument), depth),
                known_bits(&plain, &Term::Value(argument), depth),
            ] {
                let bits = bits.expect("an integer");
                assert_eq!(bits.bits, 64);
                assert!(bits.zero.bits() == 0 && bits.one.bits() == 0);
            }
            assert_eq!(num_sign_bits(&sx, &Term::Value(argument), depth), 1);
        }
    }
}

#[test]
fn builtin_declaration_metadata_survives_without_module_data() {
    let (llvm, context, function) = transfer(
        "
        declare range(i8 0, 9) i8 @llvm.ctpop.i8(i8)
        define i8 @f(i8 %x) {
          %r = call i8 @llvm.ctpop.i8(i8 %x)
          ret i8 %r
        }
        ",
        0,
    );
    let layout = DataLayout::for_module(&llvm);
    let (mut context, mut data) = (context, None);
    let rewrite = RewriteContext::new(&mut context, &function, &mut data, ()).with_layout(layout);
    let mut env = SimplifyEnv::new(&function, None, false);
    env.source = None;
    let state = SimplifyState::default();
    let sx = env.context(&rewrite, &state);
    let call = first_result(sx.mir, &function, GenericOp::BuiltinCall);
    assert_eq!(
        annotated_range(&sx, &call),
        Some(ConstantRange::non_empty(
            8,
            &BigInt::from(0),
            &BigInt::from(9)
        ))
    );
}

#[test]
fn assembly_callsite_guarantees_still_apply() {
    let text = r#"
        define ptr @pointer(ptr %p) {
          %r = call noalias nonnull ptr asm "", "=r,0"(ptr nocapture %p)
          ret ptr %r
        }
        define i8 @integer(i8 %x) {
          %r = call range(i8 0, 9) i8 asm "", "=q,0"(i8 %x)
          ret i8 %r
        }
    "#;
    let (llvm, context, function) = transfer(text, 0);
    let (mut context, mut data) = (context, Some(llvm));
    let layout = DataLayout::for_module(data.as_ref().unwrap());
    let rewrite = RewriteContext::new(&mut context, &function, &mut data, ()).with_layout(layout);
    let env = SimplifyEnv::new(&function, rewrite.data.as_ref(), false);
    let state = SimplifyState::default();
    let sx = env.context(&rewrite, &state);
    let call = first_result(sx.mir, &function, GenericOp::InlineAsmCall);
    assert!(is_known_nonzero(&sx, &call, 0));
    assert!(is_noalias_call(&sx, &call));
    let (llvm, context, function) = transfer(text, 1);
    let (mut context, mut data) = (context, Some(llvm));
    let layout = DataLayout::for_module(data.as_ref().unwrap());
    let rewrite = RewriteContext::new(&mut context, &function, &mut data, ()).with_layout(layout);
    let env = SimplifyEnv::new(&function, rewrite.data.as_ref(), false);
    let state = SimplifyState::default();
    let sx = env.context(&rewrite, &state);
    let call = first_result(sx.mir, &function, GenericOp::InlineAsmCall);
    assert_eq!(
        annotated_range(&sx, &call),
        Some(ConstantRange::non_empty(
            8,
            &BigInt::from(0),
            &BigInt::from(9)
        ))
    );
}
