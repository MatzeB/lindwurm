use llparse::llvm_ir::IrError;
use llparse::{llvm_parse, llvm_print};

#[test]
fn parallel_phi_entries_require_the_same_incoming_value() {
    let source = "define i32 @f(i1 %c) {\nentry:\n  br i1 %c, label %join, label %join\njoin:\n  %p = phi i32 [ 0, %entry ], [ 0, %entry ]\n  ret i32 %p\n}\n";
    let module = llvm_parse::parse(source).unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let invalid = source.replacen("[ 0, %entry ]", "[ 1, %entry ]", 1);
    let module = llvm_parse::parse_module_unverified(&invalid).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidPhi));
    assert!(llvm_parse::parse(&invalid).is_err());
}

fn stable(module: &llparse::llvm_ir::Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn splitting_a_conditional_edge_repairs_phi_labels_and_keeps_slot_identity() {
    let source = "define i32 @f(i1 %c, i32 %x, i32 %y) {\nentry:\n  br i1 %c, label %join, label %other, !dbg !0\nother:\n  br label %join\njoin:\n  %p = phi i32 [ %x, %entry ], [ %y, %other ]\n  ret i32 %p\n}\n!0 = !{!\"location\"}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    let [entry, other, join] = <[_; 3]>::try_from(data.blocks()).unwrap();
    let term = module.block(entry).unwrap().instructions()[0];
    let edge = module.instruction(term).unwrap().operands()[1];
    let phi = module.block(join).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    let values = [
        module.operand(slots[0]).unwrap().value,
        module.operand(slots[2]).unwrap().value,
    ];
    let split = module.split_edge(entry, 0, Some("edge".into())).unwrap();
    let split_value = module.block(split).unwrap().value;
    assert_eq!(module.successors(entry).unwrap(), vec![split, other]);
    assert_eq!(module.successors(split).unwrap(), vec![join]);
    assert_eq!(module.function(function).unwrap().blocks()[1], split);
    assert_eq!(module.instruction(phi).unwrap().operands(), slots);
    assert_eq!(module.operand(edge).unwrap().value, Some(split_value));
    assert_eq!(module.operand(slots[1]).unwrap().value, Some(split_value));
    assert_eq!(
        [
            module.operand(slots[0]).unwrap().value,
            module.operand(slots[2]).unwrap().value
        ],
        values
    );
    assert!(stable(&module).contains("edge:\n  br label %join, !dbg !0"));
}

#[test]
fn splitting_one_parallel_switch_edge_preserves_the_other_occurrences() {
    let source = "define i32 @f(i32 %tag, i32 %x) {\nentry:\n  switch i32 %tag, label %join [ i32 0, label %join i32 1, label %join ]\njoin:\n  %p = phi i32 [ %x, %entry ], [ %x, %entry ], [ %x, %entry ]\n  ret i32 %p\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let [entry, join] = <[_; 2]>::try_from(function.blocks()).unwrap();
    let entry_value = module.block(entry).unwrap().value;
    let phi = module.block(join).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    let split = module.split_edge(entry, 1, None).unwrap();
    let split_value = module.block(split).unwrap().value;
    assert_eq!(module.successors(entry).unwrap(), vec![join, split, join]);
    assert_eq!(
        module.predecessors(join).unwrap(),
        vec![entry, entry, split]
    );
    assert_eq!(module.operand(slots[1]).unwrap().value, Some(entry_value));
    assert_eq!(module.operand(slots[3]).unwrap().value, Some(split_value));
    assert_eq!(module.operand(slots[5]).unwrap().value, Some(entry_value));
    stable(&module);
}

#[test]
fn splitting_a_self_loop_edge_repairs_the_backedge_phi_and_dominance() {
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n  br label %loop\nloop:\n  %p = phi i32 [ %x, %entry ], [ %next, %loop ]\n  %next = add i32 %p, 1\n  br i1 %c, label %loop, label %exit\nexit:\n  ret i32 %next\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (function, data) = module.functions().next().unwrap();
    let body = data.blocks()[1];
    let phi = module.block(body).unwrap().instructions()[0];
    let incoming = module.instruction(phi).unwrap().operands()[3];
    let split = module.split_edge(body, 0, Some("backedge".into())).unwrap();
    assert_eq!(
        module.operand(incoming).unwrap().value,
        Some(module.block(split).unwrap().value)
    );
    assert_eq!(
        module
            .dominator_tree(function)
            .unwrap()
            .unwrap()
            .immediate_dominator(split),
        Some(body)
    );
    assert!(stable(&module).contains("[ %next, %backedge ]"));
}

#[test]
fn splitting_invoke_normal_edges_preserves_result_availability_and_exception_pads() {
    let source = include_str!("../fixtures/value_graph_landingpad.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module
        .functions()
        .find(|(_, function)| !function.declaration)
        .unwrap();
    let entry = function.blocks()[0];
    let normal = function.blocks()[1];
    assert_eq!(
        module.split_edge(entry, 1, None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let split = module
        .split_edge(entry, 0, Some("normal.edge".into()))
        .unwrap();
    assert_eq!(module.successors(split).unwrap(), vec![normal]);
    let output = stable(&module);
    assert!(output.contains("to label %normal.edge unwind label %exception"));
    assert!(output.contains("normal:\n  ret i32 %result"));
}

#[test]
fn callbr_default_edges_can_split_without_retargeting_indirect_destinations() {
    let source = "define i32 @f() {\nentry:\n  %result = callbr i32 asm \"\", \"=r,!i\"()\n          to label %normal [label %indirect]\nnormal:\n  ret i32 %result\nindirect:\n  ret i32 0\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let entry = function.blocks()[0];
    let normal = function.blocks()[1];
    let indirect = function.blocks()[2];
    assert_eq!(
        module.split_edge(entry, 1, None),
        Err(IrError::InvalidEdgeSplit)
    );
    let split = module
        .split_edge(entry, 0, Some("default.edge".into()))
        .unwrap();
    assert_eq!(module.successors(entry).unwrap(), vec![split, indirect]);
    assert_eq!(module.successors(split).unwrap(), vec![normal]);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn edge_split_failures_preserve_the_module_and_reject_unsafe_terminators() {
    let source = "define void @f(i1 %c) {\nentry:\n  br i1 %c, label %left, label %right\nleft:\n  ret void\nright:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let entry = function.blocks()[0];
    assert_eq!(
        module.split_edge(entry, 2, None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(
        module.split_edge(entry, 0, Some("entry".into())),
        Err(IrError::DuplicateName)
    );
    assert_eq!(
        module.split_edge(entry, 0, Some("c".into())),
        Err(IrError::DuplicateName)
    );
    let mut other = llparse::llvm_ir::Module::new();
    let function = other.add_function("other");
    let foreign = other.append_block(function, None).unwrap();
    assert_eq!(
        module.split_edge(foreign, 0, None),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
    let source = "define void @f(ptr %address) {\nentry:\n  indirectbr ptr %address, [label %dest]\ndest:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let entry = module.functions().next().unwrap().1.blocks()[0];
    assert_eq!(
        module.split_edge(entry, 0, None),
        Err(IrError::InvalidEdgeSplit)
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), source);
}

#[test]
fn malformed_phi_multiplicity_is_rejected_before_creating_a_block() {
    let source = "define i32 @f(i1 %c) {\nentry:\n  br i1 %c, label %join, label %join\njoin:\n  %p = phi i32 [ 0, %entry ]\n  ret i32 %p\n}\n";
    let mut module = llvm_parse::parse_module_unverified(source).unwrap();
    let entry = module.functions().next().unwrap().1.blocks()[0];
    assert_eq!(module.split_edge(entry, 0, None), Err(IrError::InvalidPhi));
    assert_eq!(module.functions().next().unwrap().1.blocks().len(), 2);
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        source
    );
}
