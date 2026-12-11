use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/predecessor_split.ll");
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn merges_distinct_inputs_and_forwards_common_values_with_parallel_edges() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (left, right, skip, join) = (
        block(&module, "left"),
        block(&module, "right"),
        block(&module, "skip"),
        block(&module, "join"),
    );
    let function = module.block(join).unwrap().parent;
    let order = module.function(function).unwrap().blocks().to_vec();
    let original = module.block(join).unwrap().instructions().to_vec();
    let ids = original
        .iter()
        .map(|&i| (i, module.instruction(i).unwrap().result))
        .collect::<Vec<_>>();
    let slots = module.instruction(original[0]).unwrap().operands().to_vec();
    let metadata = module.instruction(original[0]).unwrap().metadata().to_vec();
    let switch = module.block(left).unwrap().instructions()[0];
    let switch_slots = module.instruction(switch).unwrap().operands().to_vec();
    let switch_metadata = module.instruction(switch).unwrap().metadata().to_vec();
    let split = module
        .split_predecessors(join, &[left, right], Some("merge".into()))
        .unwrap();
    assert_eq!(
        module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .filter(|&b| b != split)
            .collect::<Vec<_>>(),
        order
    );
    assert_eq!(module.successors(left).unwrap(), [split, split]);
    assert_eq!(module.successors(right).unwrap(), [split]);
    assert_eq!(module.successors(skip).unwrap(), [join]);
    assert_eq!(module.successors(split).unwrap(), [join]);
    assert_eq!(module.instruction(switch).unwrap().operands(), switch_slots);
    assert_eq!(
        module.instruction(switch).unwrap().metadata(),
        switch_metadata
    );
    for (id, value) in ids {
        assert_eq!(module.instruction(id).unwrap().result, value);
    }
    assert_eq!(
        module.instruction(original[0]).unwrap().operands(),
        &slots[..4]
    );
    assert_eq!(
        module.instruction(original[0]).unwrap().metadata(),
        metadata
    );
    let body = module.block(split).unwrap().instructions();
    assert_eq!(body.len(), 2); // one merge PHI, followed by a branch
    let merged = module.instruction(body[0]).unwrap();
    assert_eq!(merged.opcode, Opcode::Phi);
    assert_eq!(merged.phi_incomings().unwrap().len(), 3);
    let predecessors: Vec<_> = merged
        .phi_incomings()
        .unwrap()
        .map(|pair| module.operand(pair.predecessor).unwrap().value.unwrap())
        .collect();
    assert_eq!(
        predecessors,
        [
            module.block(left).unwrap().value,
            module.block(left).unwrap().value,
            module.block(right).unwrap().value
        ]
    );
    let common_pair = module
        .instruction(original[1])
        .unwrap()
        .phi_incomings()
        .unwrap()
        .last()
        .unwrap();
    assert_eq!(
        module.operand(common_pair.value).unwrap().value,
        Some(module.function(function).unwrap().arguments()[1])
    );
    stable(&module);
}

#[test]
fn duplicate_sources_move_all_parallel_edges_without_extra_merge_phis() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let (left, join) = (block(&module, "left"), block(&module, "join"));
    let split = module
        .split_predecessors(join, &[left, left], None)
        .unwrap();
    assert_eq!(module.block(split).unwrap().instructions().len(), 1);
    assert_eq!(module.successors(left).unwrap(), [split, split]);
    assert_eq!(module.predecessors(join).unwrap().len(), 3);
    stable(&module);
}

#[test]
fn backedges_and_mixed_entry_backedge_groups_keep_cyclic_value_links_valid() {
    let source = "define i32 @f(i1 %c) {\nentry:\n br label %loop\nloop:\n %i = phi i32 [0, %entry], [%next, %loop]\n %next = add i32 %i, 1\n br i1 %c, label %loop, label %exit\nexit:\n ret i32 %i\n}\n";
    for all in [false, true] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let (entry, header) = (block(&module, "entry"), block(&module, "loop"));
        let phi = module.block(header).unwrap().instructions()[0];
        let original_value = module.instruction(phi).unwrap().result;
        let sources = if all {
            vec![entry, header]
        } else {
            vec![header]
        };
        let split = module.split_predecessors(header, &sources, None).unwrap();
        assert_eq!(module.instruction(phi).unwrap().result, original_value);
        assert!(module.successors(header).unwrap().contains(&split));
        assert_eq!(
            module.block(split).unwrap().instructions().len(),
            if all { 2 } else { 1 }
        );
        stable(&module);
    }
}

#[cfg(debug_assertions)]
#[test]
fn invalid_groups_are_rejected_before_allocating_or_changing_any_edges() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let (entry, left, join) = (
        block(&module, "entry"),
        block(&module, "left"),
        block(&module, "join"),
    );
    let before = stable(&module);
    let function = module.block(join).unwrap().parent;
    let count = module.function(function).unwrap().blocks().len();
    assert_eq!(
        module.split_predecessors(join, &[], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        module.split_predecessors(join, &[left, entry], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        module.split_predecessors(join, &[block(&other, "left")], None),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.split_predecessors(block(&other, "join"), &[left], None),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(module.function(function).unwrap().blocks().len(), count);
    assert_eq!(stable(&module), before);
    let source = format!("{SOURCE}\ndefine void @other() {{\notherentry:\n ret void\n}}\n");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let (join, other) = (block(&module, "join"), block(&module, "otherentry"));
    let before = stable(&module);
    assert_eq!(
        module.split_predecessors(join, &[other], None),
        Err(IrError::CrossFunction)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn shared_exits_without_phis_get_a_dedicated_loop_edge_block() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/strength_reduce_exit_split.ll"))
            .unwrap();
    let (entry, body, exit) = (
        block(&module, "entry"),
        block(&module, "body"),
        block(&module, "exit"),
    );
    let entry_successors = module.successors(entry).unwrap();
    let split = module.split_predecessors(exit, &[body], None).unwrap();
    assert_eq!(module.successors(entry).unwrap(), entry_successors);
    assert_eq!(module.successors(body).unwrap(), [body, split]);
    assert_eq!(module.predecessors(split).unwrap(), [body]);
    assert_eq!(module.successors(split).unwrap(), [exit]);
    assert_eq!(module.block(split).unwrap().instructions().len(), 1);
    stable(&module);
}

#[test]
fn unwind_targets_decline_while_invoke_normal_sources_split() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/lcssa_invoke_result.ll")).unwrap();
    let (invoke, unwind, exit) = (
        block(&module, "loop"),
        block(&module, "retry"),
        block(&module, "exit"),
    );
    let before = stable(&module);
    assert_eq!(
        module.split_predecessors(unwind, &[invoke], None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(stable(&module), before);
    let split = module.split_predecessors(exit, &[invoke], None).unwrap();
    assert_eq!(module.successors(invoke).unwrap(), [split, unwind]);
    assert_eq!(module.successors(split).unwrap(), [exit]);
    stable(&module);
}
