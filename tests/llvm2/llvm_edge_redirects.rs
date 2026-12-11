// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Constant, InstructionId, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

fn first(module: &Module, block: llparse::llvm_ir::BlockId) -> InstructionId {
    module.block(block).unwrap().instructions()[0]
}

#[test]
fn redirecting_each_parallel_occurrence_repairs_phis_and_preserves_surviving_slots() {
    for selected in [0, 2, 3] {
        let mut module =
            llvm_parse::parse(include_str!("../fixtures/value_graph_redirect.ll")).unwrap();
        let (function, f) = module.functions().next().unwrap();
        let [entry, old, new] = <[_; 3]>::try_from(f.blocks()).unwrap();
        let y = f.arguments()[2];
        let order = f.use_list_orders()[0];
        let term = first(&module, entry);
        let p = first(&module, old);
        let q = first(&module, new);
        let term_slots = module.instruction(term).unwrap().operands().to_vec();
        let p_slots = module.instruction(p).unwrap().operands().to_vec();
        let q_slots = module.instruction(q).unwrap().operands().to_vec();
        let edge = module
            .instruction(term)
            .unwrap()
            .switch_operands()
            .unwrap()
            .destinations()
            .nth(selected)
            .unwrap();
        assert_eq!(
            module
                .redirect_successor(entry, selected, new, &[(q, y)])
                .unwrap(),
            edge
        );
        let expected: Vec<_> = [old, new, old, old]
            .into_iter()
            .enumerate()
            .map(|(i, target)| if i == selected { new } else { target })
            .collect();
        assert_eq!(module.successors(entry).unwrap(), expected);
        assert_eq!(module.instruction(term).unwrap().operands(), term_slots);
        assert_eq!(module.instruction(q).unwrap().operands()[..2], q_slots);
        assert_eq!(
            module
                .instruction(q)
                .unwrap()
                .phi_incomings()
                .unwrap()
                .len(),
            2
        );
        let occurrence = [0, 2, 3]
            .iter()
            .position(|&index| index == selected)
            .unwrap();
        let retained: Vec<_> = p_slots
            .iter()
            .copied()
            .enumerate()
            .filter_map(|(i, slot)| (i / 2 != occurrence).then_some(slot))
            .collect();
        assert_eq!(module.instruction(p).unwrap().operands(), retained);
        for &slot in &p_slots[2 * occurrence..2 * occurrence + 2] {
            assert_eq!(module.operand(slot), Err(IrError::InvalidHandle));
        }
        assert_eq!(
            module.function(function).unwrap().blocks(),
            &[entry, old, new]
        );
        assert!(!module.use_list_order_is_active(order).unwrap());
        let output = stable(&module);
        assert!(!output.contains(", !prof"));
        assert!(output.contains(", !annotation !1"));
    }
}

#[test]
fn noops_and_rejected_parallel_values_leave_metadata_use_orders_and_links_unchanged() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_redirect.ll")).unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [entry, old, new] = <[_; 3]>::try_from(f.blocks()).unwrap();
    let [tag, x, y] = <[_; 3]>::try_from(f.arguments()).unwrap();
    let order = f.use_list_orders()[0];
    let p = first(&module, old);
    let q = first(&module, new);
    let before = stable(&module);
    let uses = module.value(x).unwrap().uses().to_vec();
    module.redirect_successor(entry, 1, new, &[]).unwrap();
    module.redirect_successor(entry, 1, new, &[(q, y)]).unwrap();
    for (index, incoming, error) in [
        (1, vec![(q, x)], IrError::InvalidPhi),
        (0, vec![], IrError::InvalidPhi),
        (0, vec![(p, x)], IrError::InvalidPhi),
        (0, vec![(q, y), (q, y)], IrError::InvalidPhi),
        (0, vec![(q, tag)], IrError::TypeMismatch),
        (0, vec![(q, x)], IrError::InvalidPhi),
        (usize::MAX, vec![(q, y)], IrError::InvalidEdgeSelection),
    ] {
        assert_eq!(
            module.redirect_successor(entry, index, new, &incoming),
            Err(error)
        );
        assert_eq!(module.value(x).unwrap().uses(), uses);
        assert!(module.use_list_order_is_active(order).unwrap());
        assert_eq!(stable(&module), before);
    }
    assert_eq!(
        module.redirect_successor(entry, 0, entry, &[]),
        Err(IrError::InvalidEdgeSelection)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn erased_old_phis_are_translated_in_new_inputs_and_parallel_value_checks() {
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n  br i1 %c, label %old, label %new\nold:\n  %p = phi i32 [ %x, %entry ]\n  #dbg_value(i32 %p, !0, !DIExpression(), !0)\n  br label %new\nnew:\n  %q = phi i32 [ %p, %old ], [ poison, %entry ]\n  ret i32 %q\n}\n!0 = !{}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [entry, old, new] = <[_; 3]>::try_from(f.blocks()).unwrap();
    let p = first(&module, old);
    let q = first(&module, new);
    let result = module.instruction(p).unwrap().result.unwrap();
    module
        .redirect_successor(entry, 0, new, &[(q, result)])
        .unwrap();
    assert!(module.instruction(p).is_err());
    assert!(module.value(result).is_err());
    assert!(module.predecessors(old).unwrap().is_empty());
    assert_eq!(module.predecessors(new).unwrap(), vec![entry, entry, old]);
    let values: Vec<_> = module
        .instruction(q)
        .unwrap()
        .phi_incomings()
        .unwrap()
        .map(|input| module.operand(input.value).unwrap().value.unwrap())
        .collect();
    assert_eq!(values.len(), 3);
    assert!(values.iter().all(|&value| matches!(
        module.value(value).unwrap().constant,
        Some(Constant::Poison)
    )));
    let output = stable(&module);
    assert!(output.contains("#dbg_value(i32 poison,"));
}

#[test]
fn redirecting_a_backedge_into_and_out_of_a_self_loop_repairs_both_phi_sets() {
    let mut module = llvm_parse::parse("define i32 @f(i32 %x) {\nentry:\n  br label %body\nbody:\n  %p = phi i32 [ %x, %entry ]\n  %next = add i32 %p, 1\n  br label %exit\nexit:\n  %q = phi i32 [ %next, %body ]\n  ret i32 %q\n}\n").unwrap();
    let (_, f) = module.functions().next().unwrap();
    let body = f.blocks()[1];
    let exit = f.blocks()[2];
    let p = first(&module, body);
    let next = module
        .instruction(module.block(body).unwrap().instructions()[1])
        .unwrap()
        .result
        .unwrap();
    let q = first(&module, exit);
    module
        .redirect_successor(body, 0, body, &[(p, next)])
        .unwrap();
    assert_eq!(module.successors(body).unwrap(), vec![body]);
    assert_eq!(
        module
            .instruction(p)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        2
    );
    assert!(module.instruction(q).is_err());
    stable(&module);
    module.redirect_successor(body, 0, exit, &[]).unwrap();
    assert_eq!(
        module
            .instruction(p)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        1
    );
    stable(&module);
}

#[test]
fn new_blocks_can_receive_the_first_incoming_value_in_a_staged_phi() {
    let mut module = llvm_parse::parse(
        "define i32 @f(i32 %x) {\nentry:\n  br label %old\nold:\n  ret i32 0\n}\n",
    )
    .unwrap();
    let (function, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let x = f.arguments()[0];
    let target = module.append_block(function, Some("new".into())).unwrap();
    let phi = module
        .append_instruction(
            target,
            Opcode::Phi,
            Some((TypeRef::I32, Some("p".into()))),
            0,
        )
        .unwrap();
    let ret = module
        .append_instruction(target, Opcode::Ret, None, 1)
        .unwrap();
    module
        .set_operand(
            module.instruction(ret).unwrap().operands()[0],
            module.instruction(phi).unwrap().result.unwrap(),
        )
        .unwrap();
    module
        .redirect_successor(entry, 0, target, &[(phi, x)])
        .unwrap();
    assert_eq!(module.predecessors(target).unwrap(), vec![entry]);
    assert_eq!(
        module
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .len(),
        1
    );
    stable(&module);
}

#[test]
fn invoke_normal_and_callbr_default_edges_preserve_call_inputs_and_properties() {
    for (source, function_index) in [
        (include_str!("../fixtures/value_graph_landingpad.ll"), 2),
        (
            include_str!("../fixtures/value_graph_call_terminators.ll"),
            2,
        ),
    ] {
        let mut module = llvm_parse::parse(source).unwrap();
        let (function, f) = module.functions().nth(function_index).unwrap();
        let entry = f.blocks()[0];
        let old_normal = f.blocks()[1];
        let id = first(&module, entry);
        let result = module.instruction(id).unwrap().result.unwrap();
        let slots = module.instruction(id).unwrap().operands().to_vec();
        let properties = module
            .instruction(id)
            .unwrap()
            .call_properties()
            .unwrap()
            .clone();
        let target = module
            .append_block(function, Some("redirected".into()))
            .unwrap();
        let phi = module
            .append_instruction(
                target,
                Opcode::Phi,
                Some((TypeRef::I32, Some("received".into()))),
                0,
            )
            .unwrap();
        let ret = module
            .append_instruction(target, Opcode::Ret, None, 1)
            .unwrap();
        module
            .set_operand(
                module.instruction(ret).unwrap().operands()[0],
                module.instruction(phi).unwrap().result.unwrap(),
            )
            .unwrap();
        module
            .redirect_successor(entry, 0, target, &[(phi, result)])
            .unwrap();
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
        assert_eq!(
            module.instruction(id).unwrap().call_properties(),
            Some(&properties)
        );
        assert_eq!(module.successors(entry).unwrap()[0], target);
        let before = stable(&module);
        assert_eq!(
            module.redirect_successor(entry, 1, old_normal, &[]),
            Err(IrError::InvalidEdgeSelection)
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn indirect_branch_targets_can_be_redirected_without_changing_the_address_slot() {
    let mut module =
        llvm_parse::parse(include_str!("../fixtures/value_graph_indirectbr.ll")).unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [entry, zero, one] = <[_; 3]>::try_from(f.blocks()).unwrap();
    let id = first(&module, entry);
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let address = module.operand(slots[0]).unwrap().value;
    assert_eq!(
        module.redirect_successor(entry, 0, one, &[]).unwrap(),
        slots[1]
    );
    assert_eq!(module.successors(entry).unwrap(), vec![one, one]);
    assert_eq!(module.predecessors(zero).unwrap(), vec![]);
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    assert_eq!(module.operand(slots[0]).unwrap().value, address);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn foreign_handles_cross_function_inputs_and_malformed_phis_fail_before_edits() {
    let source = include_str!("../fixtures/value_graph_redirect.ll");
    let mut module = llvm_parse::parse(format!(
        "{source}\ndefine i32 @other(i32 %value) {{\nentry:\n  ret i32 %value\n}}\n"
    ))
    .unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [entry, _, new] = <[_; 3]>::try_from(f.blocks()).unwrap();
    let q = first(&module, new);
    let (_, other) = module.functions().nth(1).unwrap();
    let other_block = other.blocks()[0];
    let other_value = other.arguments()[0];
    let mut foreign = Module::new();
    let foreign_function = foreign.add_function("foreign");
    let foreign_block = foreign.append_block(foreign_function, None).unwrap();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 0).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.redirect_successor(entry, 0, foreign_block, &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.redirect_successor(entry, 0, other_block, &[]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.redirect_successor(entry, 0, new, &[(q, foreign_value)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.redirect_successor(entry, 0, new, &[(q, other_value)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(stable(&module), before);
    let malformed = source.replace("[ %y, %entry ]", "[ %y, %entry ], [ %y, %entry ]");
    let mut module = llvm_parse::parse_module_unverified(&malformed).unwrap();
    let (_, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let new = f.blocks()[2];
    let y = f.arguments()[2];
    let q = first(&module, new);
    let before = llvm_print::print_module_unverified(&module).unwrap();
    assert_eq!(
        module.redirect_successor(entry, 0, new, &[(q, y)]),
        Err(IrError::InvalidPhi)
    );
    module.verify_links().unwrap();
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        before
    );
}
