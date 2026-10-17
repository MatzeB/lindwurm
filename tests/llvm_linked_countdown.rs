use llparse::llvm_ir::{FunctionId, IrError, Module};
use llparse::llvm_passes::syntax::x86_strength_reduce;
use llparse::llvm_passes::{
    form_lcssa, reduce_simple_countdown, remove_trivial_phis, simplify_loop,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("fixtures/strength_reduce_countdown.ll");
const TWO_BLOCK: &str = include_str!("fixtures/strength_reduce_two_block_countdown.ll");
const BRANCHING: &str = include_str!("fixtures/strength_reduce_branching_countdown.ll");
const BRANCHING_TWO_BLOCK: &str =
    include_str!("fixtures/strength_reduce_branching_two_block_countdown.ll");
fn function(module: &Module) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name(f.value).unwrap() == Some("f"))
        .unwrap()
        .0
}
fn without_local_names(mut module: Module) -> String {
    let values: Vec<_> = module
        .functions()
        .flat_map(|(_, f)| {
            f.arguments()
                .iter()
                .copied()
                .chain(f.blocks().iter().flat_map(|&b| {
                    let block = module.block(b).unwrap();
                    std::iter::once(block.value).chain(
                        block
                            .instructions()
                            .iter()
                            .filter_map(|&i| module.instruction(i).unwrap().result),
                    )
                }))
        })
        .collect();
    for value in values {
        module.set_name(value, None).unwrap();
    }
    llvm_print::print_module(&module).unwrap()
}

#[test]
fn matches_existing_pass_and_preserves_surviving_graph_handles() {
    for source in [
        SOURCE,
        include_str!("fixtures/strength_reduce_countdown_i16.ll"),
        include_str!("fixtures/strength_reduce_countdown_i32.ll"),
        include_str!("fixtures/strength_reduce_two_calls.ll"),
        TWO_BLOCK,
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let blocks = module.function(f).unwrap().blocks().to_vec();
        let before = module.block(blocks[1]).unwrap().instructions().to_vec();
        let distance_result = module.instruction(before[1]).unwrap().result.unwrap();
        let preserved: Vec<_> = blocks
            .iter()
            .flat_map(|&block| module.block(block).unwrap().instructions().iter().copied())
            .filter(|&i| i != before[1])
            .map(|i| (i, module.instruction(i).unwrap().result))
            .collect();
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(module.function(f).unwrap().blocks(), blocks);
        for (id, result) in preserved {
            assert_eq!(module.instruction(id).unwrap().result, result);
        }
        assert!(matches!(
            module.instruction(before[1]),
            Err(IrError::InvalidHandle)
        ));
        assert_eq!(
            module.value_uses(distance_result),
            Err(IrError::InvalidHandle)
        );
        let output = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
            output
        );
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(llvm_print::print_module(&module).unwrap(), output);

        let mut legacy = llvm_parse::syntax::parse(source).unwrap();
        let legacy_function = legacy
            .items
            .iter_mut()
            .find_map(|item| match item {
                llparse::llvm_ir::syntax::Item::Function(f) if f.name == "f" => Some(f),
                _ => None,
            })
            .unwrap();
        assert!(x86_strength_reduce(legacy_function).unwrap());
        let expected =
            llvm_parse::parse_module(&llvm_print::syntax::print_module(&legacy)).unwrap();
        assert_eq!(without_local_names(module), without_local_names(expected));
    }
}

#[test]
fn unsupported_shapes_flags_metadata_and_extra_uses_are_unchanged() {
    let sources = [
        SOURCE.replace("add i64 %i, 1", "add nsw i64 %i, 1"),
        SOURCE.replace("sub i64 %n, %i", "sub nuw i64 %n, %i"),
        SOURCE.replace("icmp eq", "icmp samesign eq"),
        SOURCE.replace("icmp eq", "icmp ne"),
        SOURCE.replace("add i64 %i, 1", "add i64 %i, 2"),
        SOURCE.replace("[ 0, %entry ]", "[ 1, %entry ]"),
        SOURCE.replace(
            "call void @g(i64 %d)",
            "call void @g(i64 %d)\n call void @g(i64 %i)",
        ),
        SOURCE.replace("add i64 %i, 1", "add i64 %i, 1, !custom !{}"),
    ];
    for source in sources {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let f = function(&module);
        let before = llvm_print::print_module(&module).unwrap();
        assert!(
            !reduce_simple_countdown(&mut module, f).unwrap(),
            "{source}"
        );
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
}

#[test]
fn handles_unnamed_values_and_odd_integer_widths() {
    let source =
        without_local_names(llvm_parse::parse_module(&SOURCE.replace("i64", "i7")).unwrap());
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!output.contains("sub i7"));
    assert!(output.contains(", -1"));
}

#[test]
fn foreign_function_does_not_change_the_module() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        reduce_simple_countdown(&mut module, function(&other)),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[test]
fn block_layout_does_not_select_the_header_latch_or_exit() {
    for (source, orders) in [
        (SOURCE, vec![vec![0, 1, 2], vec![0, 2, 1]]),
        (
            TWO_BLOCK,
            vec![
                vec![0, 1, 2, 3],
                vec![0, 1, 3, 2],
                vec![0, 2, 1, 3],
                vec![0, 2, 3, 1],
                vec![0, 3, 1, 2],
                vec![0, 3, 2, 1],
            ],
        ),
    ] {
        let mut baseline = llvm_parse::parse_module(source).unwrap();
        let f = function(&baseline);
        assert!(reduce_simple_countdown(&mut baseline, f).unwrap());
        let expected = llvm_print::print_module(&baseline).unwrap();
        for order in orders {
            let mut module = llvm_parse::parse_module(source).unwrap();
            let f = function(&module);
            let original = module.function(f).unwrap().blocks().to_vec();
            let order: Vec<_> = order.into_iter().map(|i| original[i]).collect();
            module.set_block_order(f, &order).unwrap();
            assert!(reduce_simple_countdown(&mut module, f).unwrap());
            assert_eq!(module.function(f).unwrap().blocks(), order);
            module.set_block_order(f, &original).unwrap();
            assert_eq!(llvm_print::print_module(&module).unwrap(), expected);
        }
    }
}

#[test]
fn separate_latch_preserves_calls_attributes_metadata_and_phi_backedge() {
    let source = TWO_BLOCK.replace("i64", "i7").replace(
        "call void @g(i7 %d)",
        "call void @g(i7 %d) nounwind, !custom !{}\n  call void @g(i7 %d)",
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let header = module.block(blocks[1]).unwrap().instructions().to_vec();
    let latch = module.block(blocks[2]).unwrap().instructions().to_vec();
    let call_data = module.instruction(header[2]).unwrap().data().clone();
    let call_metadata = module.instruction(header[2]).unwrap().metadata().to_vec();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(module.instruction(header[2]).unwrap().data(), &call_data);
    assert_eq!(
        module.instruction(header[2]).unwrap().metadata(),
        call_metadata
    );
    let phi = module.instruction(header[0]).unwrap();
    let incoming = phi.phi_incomings().unwrap().next().unwrap();
    assert_eq!(
        module.operand(incoming.predecessor).unwrap().value,
        Some(module.block(blocks[2]).unwrap().value)
    );
    assert_eq!(
        module.operand(incoming.value).unwrap().value,
        module.instruction(latch[0]).unwrap().result
    );
    let printed = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
}

#[test]
fn separate_latch_with_extra_counter_uses_is_unchanged() {
    for source in [
        TWO_BLOCK.replace("  %stop", "  call void @g(i64 %i.next)\n  %stop"),
        TWO_BLOCK.replace("call void @g(i64 %d)", "call void @g(i64 %i)"),
        TWO_BLOCK.replace("%i.next = add", "%i.next = add nsw"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let f = function(&module);
        let printed = llvm_print::print_module(&module).unwrap();
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(llvm_print::print_module(&module).unwrap(), printed);
    }
}

#[test]
fn branching_entry_splits_only_the_loop_edge_and_repairs_the_phi() {
    for source in [BRANCHING, BRANCHING_TWO_BLOCK] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let original = module.function(f).unwrap().blocks().to_vec();
        let (entry, bypass, header) = (original[0], original[1], original[2]);
        let entry_branch = module.block(entry).unwrap().instructions()[0];
        let entry_data = module.instruction(entry_branch).unwrap().data().clone();
        let header_body = module.block(header).unwrap().instructions().to_vec();
        let phi = header_body[0];
        let distance = header_body[1];
        let before: Vec<_> = original
            .iter()
            .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
            .filter(|&id| id != distance)
            .map(|id| (id, module.instruction(id).unwrap().result))
            .collect();
        // Public analysis continues to require a dedicated preheader.
        assert!(
            llparse::llvm_passes::analyze_affine_recurrences(&module, f)
                .unwrap()
                .is_empty()
        );
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        let blocks = module.function(f).unwrap().blocks();
        assert_eq!(blocks.len(), original.len() + 1);
        let preheader = *blocks.iter().find(|b| !original.contains(b)).unwrap();
        assert_eq!(
            blocks
                .iter()
                .copied()
                .filter(|&b| b != preheader)
                .collect::<Vec<_>>(),
            original
        );
        assert_eq!(module.successors(entry).unwrap(), [bypass, preheader]);
        assert_eq!(module.successors(preheader).unwrap(), [header]);
        assert_eq!(
            module.instruction(entry_branch).unwrap().data(),
            &entry_data
        );
        assert_eq!(module.block(bypass).unwrap().instructions().len(), 1);
        let incoming: Vec<_> = module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .collect();
        assert_eq!(
            module.operand(incoming[1].predecessor).unwrap().value,
            Some(module.block(preheader).unwrap().value)
        );
        assert_eq!(
            module.operand(incoming[1].value).unwrap().value,
            Some(module.function(f).unwrap().arguments()[1])
        );
        for (id, result) in before {
            assert_eq!(module.instruction(id).unwrap().result, result);
        }
        let printed = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
            printed
        );
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(llvm_print::print_module(&module).unwrap(), printed);
    }
}

#[test]
fn branching_entry_rewrite_matches_legacy_output() {
    let mut module = llvm_parse::parse_module(BRANCHING).unwrap();
    let f = function(&module);
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    let mut legacy = llvm_parse::syntax::parse(BRANCHING).unwrap();
    let function = legacy
        .items
        .iter_mut()
        .find_map(|item| match item {
            llparse::llvm_ir::syntax::Item::Function(f) if f.name == "f" => Some(f),
            _ => None,
        })
        .unwrap();
    assert!(x86_strength_reduce(function).unwrap());
    let expected = llvm_parse::parse_module(&llvm_print::syntax::print_module(&legacy)).unwrap();
    assert_eq!(without_local_names(module), without_local_names(expected));
}

#[test]
fn unsupported_branching_loops_do_not_get_a_speculative_preheader() {
    for source in [
        BRANCHING.replace("add i64 %i, 1", "add nsw i64 %i, 1"),
        BRANCHING.replace("add i64 %i, 1", "add i64 %i, 2"),
        BRANCHING.replace("call void @g(i64 %d)", "call void @g(i64 %i)"),
        BRANCHING.replace(
            "call void @g(i64 %d)",
            "call void @g(i64 %d)\n call void @g(i64 %i)",
        ),
        BRANCHING.replace("icmp eq", "icmp ne"),
        BRANCHING.replace("add i64 %i, 1", "add i64 %i, 1, !custom !{}"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let f = function(&module);
        let blocks = module.function(f).unwrap().blocks().to_vec();
        let printed = llvm_print::print_module(&module).unwrap();
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(module.function(f).unwrap().blocks(), blocks);
        assert_eq!(llvm_print::print_module(&module).unwrap(), printed);
    }
}

#[test]
fn branching_entry_accepts_either_edge_order_and_unnamed_values() {
    for source in [BRANCHING, BRANCHING_TWO_BLOCK] {
        let source = source
            .replace(
                "br i1 %skip, label %done, label %loop",
                "br i1 %skip, label %loop, label %done",
            )
            .replace(
                "br i1 %skip, label %done, label %header",
                "br i1 %skip, label %header, label %done",
            );
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let f = function(&module);
        let original = module.function(f).unwrap().blocks().to_vec();
        module
            .set_block_order(
                f,
                &original
                    .iter()
                    .copied()
                    .take(1)
                    .chain(original[1..].iter().rev().copied())
                    .collect::<Vec<_>>(),
            )
            .unwrap();
        let input = without_local_names(module);
        let mut module = llvm_parse::parse_module(&input).unwrap();
        let f = function(&module);
        let entry = module.function(f).unwrap().blocks()[0];
        let bypass = module.successors(entry).unwrap()[1];
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(module.successors(entry).unwrap()[1], bypass);
        module.verify().unwrap();
    }
}

#[test]
fn countdown_consumes_prepared_preheaders_without_splitting_again() {
    for source in [BRANCHING, BRANCHING_TWO_BLOCK] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module);
        let header = module.function(f).unwrap().blocks()[2];
        assert_eq!(
            simplify_loop(&mut module, header).unwrap().unwrap().len(),
            1
        );
        let order = module.function(f).unwrap().blocks().to_vec();
        let added = form_lcssa(&mut module, header).unwrap().unwrap();
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        remove_trivial_phis(&mut module, &added).unwrap();
        assert_eq!(module.function(f).unwrap().blocks(), order);
        let output = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
            output
        );
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
    }
}

#[test]
fn all_independent_countdowns_are_reduced_and_surrounding_code_is_preserved() {
    let mut module = llvm_parse::parse_module(include_str!(
        "fixtures/strength_reduce_sequential_countdowns.ll"
    ))
    .unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let outside: Vec<_> = [blocks[0], blocks[2], blocks[4]]
        .into_iter()
        .flat_map(|b| module.block(b).unwrap().instructions().iter().copied())
        .map(|id| {
            let i = module.instruction(id).unwrap();
            (
                id,
                i.result,
                i.data().clone(),
                i.operands()
                    .iter()
                    .map(|&slot| (slot, module.operand(slot).unwrap().value))
                    .collect::<Vec<_>>(),
            )
        })
        .collect();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(module.function(f).unwrap().blocks(), blocks);
    for (id, result, data, inputs) in outside {
        let instruction = module.instruction(id).unwrap();
        assert_eq!(instruction.result, result);
        assert_eq!(instruction.data(), &data);
        for (slot, value) in inputs {
            assert_eq!(module.operand(slot).unwrap().value, value);
        }
    }
    for header in [blocks[1], blocks[3]] {
        assert_eq!(module.block(header).unwrap().instructions().len(), 5);
    }
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(!reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), output);
}

#[test]
fn switch_entry_and_effectful_bypasses_are_compatible_with_countdown_rewriting() {
    let source = BRANCHING
        .replace(
            "br i1 %skip, label %done, label %loop",
            "switch i1 %skip, label %done [i1 false, label %loop]",
        )
        .replace(
            "done:\n  ret void",
            "done:\n  call void @g(i64 %n)\n  ret void",
        )
        .replace(
            "exit:\n  ret void",
            "exit:\n  call void @g(i64 %n)\n  ret void",
        );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let bypass = module.block(blocks[1]).unwrap().instructions().to_vec();
    let exit = module.block(blocks[3]).unwrap().instructions().to_vec();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(module.block(blocks[1]).unwrap().instructions(), bypass);
    assert_eq!(module.block(blocks[3]).unwrap().instructions(), exit);
    module.verify().unwrap();
}

#[test]
fn an_unsupported_loop_does_not_prevent_other_loops_from_being_reduced() {
    let source = include_str!("fixtures/strength_reduce_sequential_countdowns.ll")
        .replace("%next1 = add", "%next1 = add nsw");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = function(&module);
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let untouched: Vec<_> = module
        .block(blocks[1])
        .unwrap()
        .instructions()
        .iter()
        .map(|&id| {
            let instruction = module.instruction(id).unwrap();
            (
                id,
                instruction.data().clone(),
                instruction
                    .operands()
                    .iter()
                    .map(|&slot| (slot, module.operand(slot).unwrap().value))
                    .collect::<Vec<_>>(),
            )
        })
        .collect();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(module.block(blocks[1]).unwrap().instructions().len(), 6);
    assert_eq!(module.block(blocks[3]).unwrap().instructions().len(), 5);
    for (id, data, slots) in untouched {
        assert_eq!(module.instruction(id).unwrap().data(), &data);
        for (slot, value) in slots {
            assert_eq!(module.operand(slot).unwrap().value, value);
        }
    }
    module.verify().unwrap();
}
