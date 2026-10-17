use llparse::llvm_ir::{FunctionId, IntegerValue, IrError, Module, ValueKind};
use llparse::llvm_passes::analyze_affine_recurrences;
use llparse::llvm_passes::syntax::simple_affine_recurrences;
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0
}

#[test]
fn matches_existing_recurrence_analysis_on_strength_reduction_inputs() {
    for source in [
        include_str!("fixtures/strength_reduce_countdown.ll"),
        include_str!("fixtures/strength_reduce_countdown_i16.ll"),
        include_str!("fixtures/strength_reduce_countdown_i32.ll"),
        include_str!("fixtures/strength_reduce_two_block_countdown.ll"),
        include_str!("fixtures/strength_reduce_branching_countdown.ll"),
        include_str!("fixtures/strength_reduce_scaled_address.ll"),
        include_str!("fixtures/strength_reduce_two_indices.ll"),
    ] {
        let legacy = llvm_parse::syntax::parse(source).unwrap();
        let old = simple_affine_recurrences(legacy.function("f").unwrap());
        let module = llvm_parse::parse_module(source).unwrap();
        let before = llvm_print::print_module(&module).unwrap();
        let new = analyze_affine_recurrences(&module, function(&module)).unwrap();
        assert_eq!(new.len(), old.len(), "{source}");
        for (new, old) in new.iter().zip(old) {
            let name = |id| module.name(id).unwrap().unwrap();
            assert_eq!(name(module.block(new.header).unwrap().value), old.header);
            assert_eq!(
                name(module.block(new.preheader).unwrap().value),
                old.preheader
            );
            assert_eq!(name(module.block(new.latch).unwrap().value), old.latch);
            assert_eq!(
                name(module.instruction(new.phi).unwrap().result.unwrap()),
                old.phi
            );
            assert_eq!(
                name(module.instruction(new.update).unwrap().result.unwrap()),
                old.update
            );
            assert_eq!(new.bits, old.bits);
            assert_eq!(
                new.step,
                IntegerValue::from_llvm_literal(&old.step.to_string()).unwrap()
            );
        }
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
        module.verify().unwrap();
    }
}

fn loop_source(bits: u32, update: &str) -> String {
    format!(
        "define void @f(i{bits} %start, i{bits} %stride) {{\nentry:\n br label %loop\nloop:\n %i = phi i{bits} [%start, %entry], [%next, %loop]\n %next = {update}\n br label %loop\n}}\n"
    )
}

#[test]
fn handles_arbitrary_widths_commuted_add_and_modular_subtraction() {
    for (bits, update, expected) in [
        (7, "add nuw i7 3, %i", "3"),
        (7, "sub nsw i7 %i, 3", "-3"),
        (7, "sub i7 %i, -64", "-64"),
        (1, "sub i1 %i, true", "-1"),
        (
            128,
            "add i128 %i, 18446744073709551616",
            "18446744073709551616",
        ),
        (
            128,
            "sub i128 %i, 18446744073709551616",
            "-18446744073709551616",
        ),
        (32, "add i32 %i, add (i32 2, i32 3)", "5"),
    ] {
        let mut module = llvm_parse::parse_module(&loop_source(bits, update)).unwrap();
        let f = function(&module);
        let result = analyze_affine_recurrences(&module, f).unwrap();
        assert_eq!(result.len(), 1, "{update}");
        assert_eq!(
            result[0].step,
            IntegerValue::from_llvm_literal(expected).unwrap()
        );
        assert_eq!(result[0].start, module.function(f).unwrap().arguments()[0]);
        // Remove every local debug name: the same handles must still be found.
        let values: Vec<_> = module
            .function(f)
            .unwrap()
            .arguments()
            .iter()
            .copied()
            .chain(module.function(f).unwrap().blocks().iter().flat_map(|&b| {
                let block = module.block(b).unwrap();
                std::iter::once(block.value).chain(
                    block
                        .instructions()
                        .iter()
                        .filter_map(|&i| module.instruction(i).unwrap().result),
                )
            }))
            .collect();
        for value in values {
            module.set_name(value, None).unwrap();
        }
        assert_eq!(analyze_affine_recurrences(&module, f).unwrap(), result);
        module.verify().unwrap();
    }
}

#[test]
fn skips_symbolic_poison_and_non_affine_updates() {
    for update in [
        "add i32 %i, %stride",
        "sub i32 3, %i",
        "mul i32 %i, 3",
        "add i32 %i, poison",
        "add i32 %i, undef",
    ] {
        let module = llvm_parse::parse_module(&loop_source(32, update)).unwrap();
        assert!(
            analyze_affine_recurrences(&module, function(&module))
                .unwrap()
                .is_empty(),
            "{update}"
        );
    }
}

#[test]
fn rejects_foreign_handles_and_reports_unlinked_updates() {
    let source = loop_source(32, "add i32 %i, 1");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let other = llvm_parse::parse_module(&source).unwrap();
    assert_eq!(
        analyze_affine_recurrences(&module, function(&other)),
        Err(IrError::ForeignHandle)
    );
    let f = function(&module);
    let recurrence = analyze_affine_recurrences(&module, f).unwrap().remove(0);
    let slot = module.instruction(recurrence.update).unwrap().operands()[1];
    module.clear_operand(slot).unwrap();
    assert_eq!(
        analyze_affine_recurrences(&module, f),
        Err(IrError::BrokenLink)
    );
    assert!(matches!(
        module.value(recurrence.start).unwrap().kind,
        ValueKind::Argument { .. }
    ));
}

#[test]
fn skips_unreachable_cycles_and_updates_outside_the_latch() {
    for source in [
        "define void @f(i32 %start) {\nentry:\n ret void\npreheader:\n br label %loop\nloop:\n %i = phi i32 [%start, %preheader], [%next, %loop]\n %next = add i32 %i, 1\n br label %loop\n}\n",
        "define void @f(i32 %start) {\nentry:\n br label %header\nheader:\n %i = phi i32 [%start, %entry], [%next, %latch]\n %next = add i32 %i, 1\n br label %latch\nlatch:\n br label %header\n}\n",
    ] {
        let module = llvm_parse::parse_module(source).unwrap();
        module.verify().unwrap();
        assert!(
            analyze_affine_recurrences(&module, function(&module))
                .unwrap()
                .is_empty()
        );
    }
}
