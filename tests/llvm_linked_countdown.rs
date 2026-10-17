use llparse::llvm_ir::{FunctionId, IrError, Module};
use llparse::llvm_passes::{reduce_simple_countdown, x86_strength_reduce};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("fixtures/strength_reduce_countdown.ll");
const TWO_BLOCK: &str = include_str!("fixtures/strength_reduce_two_block_countdown.ll");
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
        include_str!("fixtures/strength_reduce_branching_countdown.ll").into(),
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
