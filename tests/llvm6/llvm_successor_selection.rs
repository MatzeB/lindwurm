use llparse::llvm_ir::{Constant, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
    output
}

#[test]
fn selecting_a_branch_preserves_handles_metadata_and_side_effecting_conditions() {
    let source = "declare i1 @condition()\ndefine i32 @f(i32 %x) {\nentry:\n  %c = call i1 @condition()\n  br i1 %c, label %left, label %right, !dbg !0, !llvm.loop !1, !annotation !0, !prof !2\nleft:\n  %l = phi i32 [ %x, %entry ]\n  ret i32 %l\nright:\n  %p = phi i32 [ %x, %entry ]\n  #dbg_value(i32 %p, !0, !DIExpression(), !0)\n  %q = add i32 %p, 1\n  ret i32 %q\n}\n!0 = !{}\n!1 = distinct !{!1}\n!2 = !{!\"branch_weights\", i32 4, i32 2}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().nth(1).unwrap();
    let [entry, left, right] = <[_; 3]>::try_from(function.blocks()).unwrap();
    let call = module.block(entry).unwrap().instructions()[0];
    let term = module.block(entry).unwrap().instructions()[1];
    let slots = module.instruction(term).unwrap().operands().to_vec();
    let left_phi = module.block(left).unwrap().instructions()[0];
    let left_slots = module.instruction(left_phi).unwrap().operands().to_vec();
    let right_phi = module.block(right).unwrap().instructions()[0];
    let right_result = module.instruction(right_phi).unwrap().result.unwrap();
    let sum = module.block(right).unwrap().instructions()[1];
    let items = module.items().to_vec();
    assert_eq!(module.select_successor(entry, 0), Ok(term));
    assert_eq!(module.instruction(term).unwrap().opcode, Opcode::Br);
    assert_eq!(module.instruction(term).unwrap().operands(), &[slots[1]]);
    assert_eq!(module.operand(slots[1]).unwrap().index, 0);
    assert_eq!(module.operand(slots[0]), Err(IrError::InvalidHandle));
    assert_eq!(module.operand(slots[2]), Err(IrError::InvalidHandle));
    assert_eq!(module.instruction(left_phi).unwrap().operands(), left_slots);
    assert_eq!(module.block(entry).unwrap().instructions(), &[call, term]);
    assert!(module.instruction(right_phi).is_err());
    assert!(matches!(
        module.value(right_result),
        Err(IrError::InvalidHandle)
    ));
    let value = module
        .operand(module.instruction(sum).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    assert_eq!(
        module.value(value).unwrap().constant(),
        Some(&Constant::Poison)
    );
    assert_eq!(module.successors(entry).unwrap(), vec![left]);
    assert!(module.predecessors(right).unwrap().is_empty());
    assert_eq!(module.items(), items);
    let metadata: Vec<_> = module
        .instruction(term)
        .unwrap()
        .metadata()
        .iter()
        .map(|attachment| module.metadata_kinds.name(attachment.kind))
        .collect();
    assert_eq!(
        metadata,
        vec![b"dbg".as_slice(), b"llvm.loop", b"annotation"]
    );
    let output = stable(&module);
    assert!(output.contains("#dbg_value(i32 poison,"));
    assert!(output.contains("%q = add i32 poison, 1"));
    assert!(output.contains("%c = call i1 @condition()"));
}

#[test]
fn switch_selection_keeps_the_corresponding_parallel_phi_occurrence() {
    let source = "define i32 @f(i32 %tag, i32 %x, i32 %y) {\nentry:\n  switch i32 %tag, label %join [ i32 0, label %other i32 1, label %join i32 2, label %join ]\nother:\n  br label %join\njoin:\n  %p = phi i32 [ %x, %entry ], [ %x, %entry ], [ %x, %entry ], [ %y, %other ]\n  ret i32 %p\n}\n";
    for selected in 0..4 {
        let mut module = llvm_parse::parse(source).unwrap();
        let (_, function) = module.functions().next().unwrap();
        let [entry, other, join] = <[_; 3]>::try_from(function.blocks()).unwrap();
        let tag = function.arguments()[0];
        let term = module.block(entry).unwrap().instructions()[0];
        let term_slots = module.instruction(term).unwrap().operands().to_vec();
        let phi = module.block(join).unwrap().instructions()[0];
        let phi_slots = module.instruction(phi).unwrap().operands().to_vec();
        module.select_successor(entry, selected).unwrap();
        assert_eq!(
            module.instruction(term).unwrap().operands(),
            &[term_slots[1 + selected * 2]]
        );
        assert!(module.uses(tag).unwrap().is_empty());
        let expected = match selected {
            0 => vec![phi_slots[0], phi_slots[1], phi_slots[6], phi_slots[7]],
            1 => vec![phi_slots[6], phi_slots[7]],
            2 => vec![phi_slots[2], phi_slots[3], phi_slots[6], phi_slots[7]],
            3 => vec![phi_slots[4], phi_slots[5], phi_slots[6], phi_slots[7]],
            _ => unreachable!(),
        };
        assert_eq!(module.instruction(phi).unwrap().operands(), expected);
        for (index, &slot) in expected.iter().enumerate() {
            assert_eq!(module.operand(slot).unwrap().index, index);
        }
        assert_eq!(
            module.successors(entry).unwrap(),
            vec![if selected == 1 { other } else { join }]
        );
        stable(&module);
    }
}

#[test]
fn parallel_conditional_edges_remove_one_phi_pair() {
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n  br i1 %c, label %join, label %join\njoin:\n  %p = phi i32 [ %x, %entry ], [ %x, %entry ]\n  ret i32 %p\n}\n";
    for selected in 0..2 {
        let mut module = llvm_parse::parse(source).unwrap();
        let (_, function) = module.functions().next().unwrap();
        let entry = function.blocks()[0];
        let join = function.blocks()[1];
        let phi = module.block(join).unwrap().instructions()[0];
        let slots = module.instruction(phi).unwrap().operands().to_vec();
        module.select_successor(entry, selected).unwrap();
        assert_eq!(
            module.instruction(phi).unwrap().operands(),
            &slots[selected * 2..selected * 2 + 2]
        );
        assert_eq!(module.predecessors(join).unwrap(), vec![entry]);
        stable(&module);
    }
}

#[test]
fn self_loop_selection_repairs_backedge_phis_and_fresh_dominance() {
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n  br label %loop\nloop:\n  %p = phi i32 [ %x, %entry ], [ %next, %loop ]\n  %next = add i32 %p, 1\n  br i1 %c, label %loop, label %exit\nexit:\n  ret i32 %next\n}\n";
    for selected in 0..2 {
        let mut module = llvm_parse::parse(source).unwrap();
        let (function, data) = module.functions().next().unwrap();
        let [entry, body, exit] = <[_; 3]>::try_from(data.blocks()).unwrap();
        let phi = module.block(body).unwrap().instructions()[0];
        let slots = module.instruction(phi).unwrap().operands().to_vec();
        let term = module.select_successor(body, selected).unwrap();
        let expected = if selected == 0 {
            slots.as_slice()
        } else {
            &slots[..2]
        };
        assert_eq!(module.instruction(phi).unwrap().operands(), expected);
        assert_eq!(
            module.predecessors(body).unwrap(),
            if selected == 0 {
                vec![entry, body]
            } else {
                vec![entry]
            }
        );
        if selected == 1 {
            assert_eq!(
                module
                    .dominator_tree(function)
                    .unwrap()
                    .unwrap()
                    .immediate_dominator(exit),
                Some(body)
            );
        }
        let before = stable(&module);
        assert_eq!(module.select_successor(body, 0), Ok(term));
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn dropping_a_closed_unreachable_backedge_erases_cyclic_zero_input_phis() {
    let source = "define void @f(i1 %c) {\nentry:\n  ret void\ndead:\n  %a = phi i32 [ %b, %dead ]\n  %b = phi i32 [ %a, %dead ]\n  br i1 %c, label %dead, label %exit\nexit:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let dead = function.blocks()[1];
    let instructions = module.block(dead).unwrap().instructions().to_vec();
    let term = module.select_successor(dead, 1).unwrap();
    assert_eq!(term, instructions[2]);
    assert_eq!(module.block(dead).unwrap().instructions(), &[term]);
    assert!(module.instruction(instructions[0]).is_err());
    assert!(module.instruction(instructions[1]).is_err());
    assert!(module.predecessors(dead).unwrap().is_empty());
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_indices_foreign_blocks_and_unsupported_terminators_do_not_change_state() {
    for source in [
        "define void @f(i1 %c) {\nentry:\n  br i1 %c, label %left, label %right\nleft:\n  ret void\nright:\n  ret void\n}\n",
        "define void @f(ptr %address) {\nentry:\n  indirectbr ptr %address, [label %dest]\ndest:\n  ret void\n}\n",
        include_str!("../fixtures/value_graph_landingpad.ll"),
    ] {
        let mut module = llvm_parse::parse(source).unwrap();
        let entry = module
            .functions()
            .find(|(_, function)| !function.declaration)
            .unwrap()
            .1
            .blocks()[0];
        let before = stable(&module);
        assert_eq!(
            module.select_successor(entry, usize::MAX),
            Err(IrError::InvalidEdgeSelection)
        );
        if module
            .instruction(*module.block(entry).unwrap().instructions().last().unwrap())
            .unwrap()
            .opcode
            != Opcode::Br
        {
            assert_eq!(
                module.select_successor(entry, 0),
                Err(IrError::InvalidEdgeSelection)
            );
        }
        let mut other = Module::new();
        let function = other.add_function("other");
        let foreign = other.append_block(function, None).unwrap();
        assert_eq!(
            module.select_successor(foreign, 0),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn malformed_phi_edges_are_rejected_before_any_edits() {
    for incoming in ["[ 0, %entry ]", "[ 0, %entry ], [ 1, %entry ]"] {
        let source = format!(
            "define i32 @f(i1 %c) {{\nentry:\n  br i1 %c, label %join, label %join\njoin:\n  %p = phi i32 {incoming}\n  ret i32 %p\n}}\n"
        );
        let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
        let entry = module.functions().next().unwrap().1.blocks()[0];
        let before = llvm_print::print_module_unverified(&module).unwrap();
        assert_eq!(module.select_successor(entry, 0), Err(IrError::InvalidPhi));
        assert_eq!(
            llvm_print::print_module_unverified(&module).unwrap(),
            before
        );
        module.verify_links().unwrap();
    }
}
