// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{InstructionId, Module, Opcode, ValueKind};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/instruction_comparison.ll");
fn instruction(m: &Module, name: &str) -> InstructionId {
    m.functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .find(|&i| {
            m.instruction(i)
                .unwrap()
                .result
                .is_some_and(|v| m.name_str(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
#[test]
fn native_properties_result_types_and_all_operand_roles_participate() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&m);
    for (left, right, operation, identical) in [
        ("a", "b", true, true),
        ("a", "cross", true, true),
        ("a", "commuted", true, false),
        ("a", "flagged", false, false),
        ("a", "other", false, false),
        ("t8", "t16", false, false),
        ("zext", "sext", false, false),
        ("p32", "p64", false, false),
        ("eq", "ne", false, false),
        ("fp", "dp", false, false),
        ("g32", "g64", false, false),
        ("g32", "gb", false, false),
        ("l0", "l1", false, false),
        ("l0", "lv", false, false),
        ("a0", "a8", false, false),
        ("a0", "af", false, false),
        ("cas0", "cas1", false, false),
        ("old", "success", false, false),
        ("e0", "e1", false, false),
        ("v0", "v1", true, false),
        ("s0", "s1", true, false),
        ("c0", "c1", true, true),
        ("c0", "c2", false, false),
        ("c0", "c3", true, false),
        ("c0", "c4", false, false),
        ("phi0", "phi1", true, false),
        ("phi0", "phi2", true, true),
    ] {
        let (a, b) = (instruction(&m, left), instruction(&m, right));
        for (a, b) in [(a, b), (b, a)] {
            assert_eq!(
                m.instructions_have_same_operation(a, b).unwrap(),
                operation,
                "{left}/{right}"
            );
            assert_eq!(
                m.instructions_are_identical(a, b).unwrap(),
                identical,
                "{left}/{right}"
            );
        }
    }
    assert_eq!(stable(&m), before);
}
#[test]
fn representation_identity_does_not_mean_executions_are_mergeable() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    stable(&m);
    // Allocas yield fresh storage, loads read mutable state, freezes can make
    // independent choices, and calls can have effects. Identity is not CSE.
    for (left, right) in [("a0", "a1"), ("fr0", "fr1"), ("c0", "c1")] {
        assert!(
            m.instructions_are_identical(instruction(&m, left), instruction(&m, right))
                .unwrap()
        );
    }
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let source = instruction(&m, "l0");
    let f = m
        .block(m.instruction(source).unwrap().parent)
        .unwrap()
        .parent;
    let exit = *m.function(f).unwrap().blocks().last().unwrap();
    let after_stores = *m.block(exit).unwrap().instructions().last().unwrap();
    let clone = m
        .clone_instruction_before(source, after_stores, Some("another_load".into()), &[])
        .unwrap();
    assert!(m.instructions_are_identical(source, clone).unwrap());
    let blocks = m
        .function(
            m.block(m.instruction(source).unwrap().parent)
                .unwrap()
                .parent,
        )
        .unwrap()
        .blocks();
    let entry = *m.block(blocks[0]).unwrap().instructions().last().unwrap();
    let left = *m.block(blocks[1]).unwrap().instructions().last().unwrap();
    let right = *m.block(blocks[2]).unwrap().instructions().last().unwrap();
    assert!(!m.instructions_have_same_operation(entry, left).unwrap());
    assert!(m.instructions_are_identical(left, right).unwrap());
    let stores: Vec<_> = m
        .block(blocks[0])
        .unwrap()
        .instructions()
        .iter()
        .copied()
        .filter(|&i| m.instruction(i).unwrap().opcode == Opcode::Store)
        .collect();
    assert!(
        m.instructions_have_same_operation(stores[0], stores[1])
            .unwrap()
    );
    assert!(!m.instructions_are_identical(stores[0], stores[1]).unwrap());
    stable(&m);
}
#[test]
fn metadata_order_and_debug_locations_are_ignored_but_other_node_identities_are_not() {
    let source = format!(
        "{}\n!12=distinct !{{}}\n",
        include_str!("../fixtures/value_graph_rewrite.ll")
    );
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let original = instruction(&m, "r");
    let copy = m
        .clone_instruction_before(original, original, Some("copy".into()), &[])
        .unwrap();
    assert!(m.instructions_are_identical(original, copy).unwrap());
    let mut metadata = m.instruction(copy).unwrap().metadata().to_vec();
    metadata.reverse();
    m.set_instruction_metadata(copy, metadata).unwrap();
    m.set_instruction_metadata_attachment(copy, llparse::llvm_ir::metadata_kinds::MD_DBG, None)
        .unwrap();
    assert!(m.instructions_are_identical(original, copy).unwrap());
    m.set_instruction_metadata_attachment(
        copy,
        llparse::llvm_ir::metadata_kinds::MD_ANNOTATION,
        None,
    )
    .unwrap();
    assert!(m.instructions_have_same_operation(original, copy).unwrap());
    assert!(!m.instructions_are_identical(original, copy).unwrap());
    let original_metadata = m.instruction(original).unwrap().metadata().to_vec();
    m.set_instruction_metadata(copy, original_metadata).unwrap();
    let distinct = m.metadata_reference(12);
    let md_custom = m.metadata_kinds.register("custom");
    m.set_instruction_metadata_attachment(copy, md_custom, Some(distinct))
        .unwrap();
    assert!(!m.instructions_are_identical(original, copy).unwrap());
    stable(&m);
}
#[cfg(debug_assertions)]
#[test]
fn invalid_and_unfilled_handles_are_errors_even_when_comparing_to_themselves() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let original = instruction(&m, "a");
    let foreign = llvm_parse::parse_module(SOURCE).unwrap();
    let other = instruction(&foreign, "a");
    for (a, b) in [(original, other), (other, original), (other, other)] {
        assert!(m.instructions_have_same_operation(a, b).is_err());
        assert!(m.instructions_are_identical(a, b).is_err());
    }
    let copy = m
        .clone_instruction_before(original, original, None, &[])
        .unwrap();
    m.erase_instruction(copy).unwrap();
    assert!(m.instructions_are_identical(copy, copy).is_err());
    let empty = m
        .insert_instruction_before(
            original,
            Opcode::Add,
            Some((TypeRef::I32, Some("empty".into()))),
            2,
        )
        .unwrap();
    assert!(m.instructions_have_same_operation(empty, empty).is_err());
    assert!(m.instructions_are_identical(empty, original).is_err());
    let values = m
        .instruction(original)
        .unwrap()
        .operands()
        .iter()
        .map(|&s| m.operand(s).unwrap().value.unwrap())
        .collect::<Vec<_>>();
    let slots = m.instruction(empty).unwrap().operands().to_vec();
    m.set_operands(&slots.into_iter().zip(values).collect::<Vec<_>>())
        .unwrap();
    assert!(m.instructions_are_identical(empty, original).unwrap());
    assert!(
        matches!(m.value(m.instruction(empty).unwrap().result.unwrap()).unwrap().kind,ValueKind::Instruction(id) if id==empty)
    );
    stable(&m);
}
