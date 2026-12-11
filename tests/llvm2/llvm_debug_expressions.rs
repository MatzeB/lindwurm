use llparse::llvm_ir::DebugSymbol as S;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn operation(opcode: S, arguments: &[u64]) -> DebugExpressionOperation {
    DebugExpressionOperation::new(opcode, arguments.to_vec()).unwrap()
}

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
    text
}

#[test]
fn tagged_operations_cover_llvm_word_arities_and_keep_arguments_out_of_opcode_positions() {
    let operations = vec![
        operation(S::DwOpDeref, &[]),
        operation(S::DwOpConstu, &[S::DwOpPlus.value()]),
        operation(S::DwOpConsts, &[u64::MAX]),
        operation(S::DwOpBreg0, &[8]),
        operation(S::DwOpBreg31, &[u64::MAX - 7]),
        operation(S::DwOpReg31, &[]),
        operation(S::DwOpRegx, &[31]),
        operation(S::DwOpBregx, &[99, 8]),
        operation(S::DwOpLlvmConvert, &[64, S::DwAteSigned.value()]),
        operation(S::DwOpLlvmTagOffset, &[3]),
        operation(S::DwOpLlvmEntryValue, &[1]),
        operation(S::DwOpLlvmArg, &[0]),
        operation(S::DwOpDerefSize, &[8]),
        operation(S::DwOpPlusUconst, &[42]),
        operation(S::DwOpLlvmFragment, &[0, 32]),
    ];
    let expression = DebugExpression::from_operations(operations.clone());
    assert_eq!(expression.operations(), Ok(operations));
    assert_eq!(DebugExpression::default().operations(), Ok(vec![]));
    assert_eq!(S::DwAteSigned.expression_argument_count(), None);
    assert_eq!(
        DebugExpressionOperation::new(S::DwAteSigned, vec![]),
        Err(DebugExpressionError::InvalidOpcode(S::DwAteSigned))
    );
    assert_eq!(
        DebugExpressionOperation::new(S::DwOpConstu, vec![]),
        Err(DebugExpressionError::ArgumentCount {
            opcode: S::DwOpConstu,
            expected: 1,
            actual: 0
        })
    );
    assert_eq!(
        DebugExpressionOperation::new(S::DwOpDeref, vec![8]),
        Err(DebugExpressionError::ArgumentCount {
            opcode: S::DwOpDeref,
            expected: 0,
            actual: 1
        })
    );
    // DIExpression uses LLVM's framing, not the general DWARF bytecode grammar.
    assert_eq!(S::DwOpAddr.expression_argument_count(), Some(0));
}

#[test]
fn source_symbols_and_numeric_words_share_native_meaning_without_mutating_metadata() {
    let module = llvm_parse::parse_module("!0 = !DIExpression(DW_OP_LLVM_convert, 32, DW_ATE_signed, DW_OP_stack_value, DW_OP_LLVM_fragment, 8, 16)\n!1 = !DIExpression(4097, 32, 5, 159, 4096, 8, 16)\n").unwrap();
    let ids: Vec<_> = module.metadata_nodes().map(|(id, _)| id).collect();
    let before = format!("{module:?}");
    let first = module.debug_expression(ids[0]).unwrap().unwrap();
    assert_eq!(module.debug_expression(ids[1]), Ok(Some(first.clone())));
    assert_eq!(first.operations().unwrap()[0].opcode(), S::DwOpLlvmConvert);
    assert_eq!(first.operations().unwrap()[0].arguments(), &[32, 5]);
    assert_eq!(
        first.fragment(),
        Ok(Some(DebugExpressionFragment {
            offset_in_bits: 8,
            size_in_bits: 16
        }))
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn unknown_and_truncated_streams_are_lossless_and_decode_with_precise_errors() {
    let unknown = DebugExpression::from_elements(vec![S::DwOpDeref.value(), u64::MAX]);
    assert_eq!(
        unknown.operations(),
        Err(DebugExpressionError::UnknownOpcode {
            offset: 1,
            code: u64::MAX
        })
    );
    let truncated =
        DebugExpression::from_elements(vec![S::DwOpDeref.value(), S::DwOpLlvmConvert.value(), 64]);
    assert_eq!(
        truncated.operations(),
        Err(DebugExpressionError::Truncated {
            offset: 1,
            opcode: S::DwOpLlvmConvert,
            expected: 2,
            remaining: 1
        })
    );
    assert!(truncated.fragment().is_err());
    let mut module = Module::new();
    let a = module.add_debug_expression(unknown.clone()).unwrap();
    let b = module.add_debug_expression(truncated.clone()).unwrap();
    module
        .add_named_metadata("expressions".into(), vec![a, b])
        .unwrap();
    assert_eq!(module.debug_expression(a), Ok(Some(unknown)));
    assert_eq!(module.debug_expression(b), Ok(Some(truncated)));
    let text = stable(&module);
    assert!(text.contains("18446744073709551615"));
}

#[test]
fn native_editing_preserves_identity_distinctness_numbering_and_noop_hints() {
    let mut module = llvm_parse::parse_module("@g = global i32 0\n@p = global ptr @g\n@q = global ptr @g\n!0 = distinct !DIExpression(35, 8)\n!expressions = !{!0}\nuselistorder ptr @g, { 1, 0 }\n").unwrap();
    let id = module.metadata_reference(0);
    let root = module.named_metadata_id("expressions").unwrap();
    let expression = module.debug_expression(id).unwrap().unwrap();
    let before = format!("{module:?}");
    assert!(stable(&module).contains("uselistorder"));
    module.set_debug_expression(id, expression).unwrap();
    assert_eq!(format!("{module:?}"), before);
    let expression = DebugExpression::from_operations([operation(S::DwOpPlusUconst, &[9])]);
    module.set_debug_expression(id, expression.clone()).unwrap();
    assert_eq!(module.debug_expression(id), Ok(Some(expression)));
    assert_eq!(module.metadata_node(id).unwrap().number, Some(0));
    assert!(module.metadata_node(id).unwrap().distinct);
    assert_eq!(module.named_metadata(root).unwrap().operands, vec![id]);
    let text = stable(&module);
    assert!(text.contains("!0 = distinct !DIExpression(DW_OP_plus_uconst, 9)"));
    assert!(!text.contains("uselistorder"));
}

#[cfg(debug_assertions)]
#[test]
fn shells_wrong_kinds_foreign_handles_and_failures_follow_metadata_transactions() {
    let mut module = Module::new();
    let shell = module.reserve_inline_metadata(true);
    assert_eq!(module.debug_expression(shell), Err(IrError::BrokenLink));
    module
        .set_debug_expression(shell, DebugExpression::default())
        .unwrap();
    assert_eq!(
        module.debug_expression(shell),
        Ok(Some(DebugExpression::default()))
    );
    let tuple = module
        .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
        .unwrap();
    assert_eq!(module.debug_expression(tuple), Ok(None));
    let numbered = module.metadata_reference(5);
    let before = format!("{module:?}");
    assert_eq!(
        module.set_debug_expression(tuple, DebugExpression::default()),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(
        module.set_debug_expression(numbered, DebugExpression::default()),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut other = Module::new();
    assert_eq!(other.debug_expression(shell), Err(IrError::ForeignHandle));
    assert_eq!(
        other.set_debug_expression(shell, DebugExpression::default()),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.define_debug_expression(5, false, DebugExpression::default()),
        Ok(numbered)
    );
    module
        .add_named_metadata("expressions".into(), vec![shell, tuple, numbered])
        .unwrap();
    stable(&module);
}

#[test]
fn fragment_and_location_queries_preserve_full_width_data_without_count_overflow() {
    let expression = DebugExpression::from_operations([
        operation(S::DwOpLlvmArg, &[u64::MAX]),
        operation(S::DwOpLlvmArg, &[2]),
        operation(S::DwOpLlvmArg, &[2]),
        operation(S::DwOpPlus, &[]),
        operation(S::DwOpLlvmFragment, &[u64::MAX, 8]),
    ]);
    assert_eq!(
        expression
            .location_operands()
            .unwrap()
            .into_iter()
            .collect::<Vec<_>>(),
        vec![2, u64::MAX]
    );
    assert_eq!(
        expression.fragment(),
        Ok(Some(DebugExpressionFragment {
            offset_in_bits: u64::MAX,
            size_in_bits: 8
        }))
    );
    assert_eq!(DebugExpression::default().fragment(), Ok(None));
    assert!(
        DebugExpression::default()
            .location_operands()
            .unwrap()
            .is_empty()
    );
}
