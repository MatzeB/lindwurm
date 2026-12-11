use llparse::llvm_ir::{Constant, InstructionId, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

fn terminator(module: &Module, block_index: usize) -> InstructionId {
    let block = module.functions().next().unwrap().1.blocks()[block_index];
    *module.block(block).unwrap().instructions().last().unwrap()
}

const PARALLEL: &str = r#"
define i32 @f(i8 %tag, i32 %x, i32 %y) {
entry:
  switch i8 %tag, label %join [ i8 0, label %other i8 1, label %join i8 2, label %join ], !prof !0, !dbg !1
other:
  br label %join
join:
  %p = phi i32 [ %x, %entry ], [ %x, %entry ], [ %x, %entry ], [ %y, %other ]
  ret i32 %p
  uselistorder i32 %x, { 2, 0, 1 }
}
!0 = !{!"branch_weights", i32 1, i32 2, i32 3, i32 4}
!1 = !{}
"#;

#[test]
fn removing_cases_repairs_the_corresponding_parallel_phi_and_preserves_order() {
    for selected in 0..3 {
        let mut module = llvm_parse::parse(PARALLEL).unwrap();
        let blocks = module.functions().next().unwrap().1.blocks().to_vec();
        let [entry, other, join] = <[_; 3]>::try_from(blocks).unwrap();
        let switch = terminator(&module, 0);
        let slots = module.instruction(switch).unwrap().operands().to_vec();
        let phi = module.block(join).unwrap().instructions()[0];
        let phi_slots = module.instruction(phi).unwrap().operands().to_vec();
        module.remove_switch_case(switch, selected).unwrap();
        let expected: Vec<_> = slots
            .iter()
            .copied()
            .enumerate()
            .filter(|(i, _)| *i / 2 != selected + 1)
            .map(|(_, slot)| slot)
            .collect();
        assert_eq!(module.instruction(switch).unwrap().operands(), expected);
        assert_eq!(module.instruction(switch).unwrap().opcode, Opcode::Switch);
        for (index, &slot) in expected.iter().enumerate() {
            assert_eq!(module.operand(slot).unwrap().index, index);
        }
        for &slot in &slots[2 + selected * 2..4 + selected * 2] {
            assert_eq!(module.operand(slot), Err(IrError::InvalidHandle));
        }
        let expected_phi = match selected {
            0 => phi_slots.clone(),
            1 => [phi_slots[..2].to_vec(), phi_slots[4..].to_vec()].concat(),
            2 => [phi_slots[..4].to_vec(), phi_slots[6..].to_vec()].concat(),
            _ => unreachable!(),
        };
        assert_eq!(module.instruction(phi).unwrap().operands(), expected_phi);
        for (index, &slot) in expected_phi.iter().enumerate() {
            assert_eq!(module.operand(slot).unwrap().index, index);
        }
        assert_eq!(
            module
                .predecessors(join)
                .unwrap()
                .iter()
                .filter(|&&p| p == entry)
                .count(),
            if selected == 0 { 3 } else { 2 }
        );
        assert_eq!(
            module.predecessors(other).unwrap().len(),
            usize::from(selected != 0)
        );
        let output = stable(&module);
        assert!(output.contains("!dbg !1"));
        assert!(!output.contains(", !prof"));
        assert!(!output.contains("uselistorder"));
    }
}

#[test]
fn adding_a_new_predecessor_updates_all_phis_and_preserves_existing_slots() {
    let source = r#"
define i32 @f(i8 %tag, i1 %c, i32 %x, i32 %y, ptr %address) {
entry:
  br i1 %c, label %dispatch, label %other
dispatch:
  switch i8 %tag, label %exit []
other:
  br label %join
join:
  %p = phi i32 [ %y, %other ]
  %q = phi ptr [ null, %other ]
  store i32 %p, ptr %q
  ret i32 %p
exit:
  ret i32 0
}
"#;
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let arguments = function.arguments().to_vec();
    let dispatch = function.blocks()[1];
    let join = function.blocks()[3];
    let switch = terminator(&module, 1);
    let old_switch_slots = module.instruction(switch).unwrap().operands().to_vec();
    let phis = module.block(join).unwrap().instructions()[..2].to_vec();
    let old_phi_slots: Vec<_> = phis
        .iter()
        .map(|&phi| module.instruction(phi).unwrap().operands().to_vec())
        .collect();
    let seven = module.add_integer_constant(Type::Integer(8), 7).unwrap();
    // The incoming list is keyed by PHI handle, not by its position in the block.
    assert_eq!(
        module.append_switch_case(
            switch,
            seven,
            join,
            &[(phis[1], arguments[4]), (phis[0], arguments[2])]
        ),
        Ok(0)
    );
    assert_eq!(
        &module.instruction(switch).unwrap().operands()[..2],
        old_switch_slots
    );
    for (i, &phi) in phis.iter().enumerate() {
        let slots = module.instruction(phi).unwrap().operands();
        assert_eq!(&slots[..2], old_phi_slots[i]);
        assert_eq!(
            module.operand(slots[3]).unwrap().value,
            Some(module.block(dispatch).unwrap().value)
        );
    }
    stable(&module);
    module.remove_switch_case(switch, 0).unwrap();
    assert_eq!(
        module.instruction(switch).unwrap().operands(),
        old_switch_slots
    );
    for (i, &phi) in phis.iter().enumerate() {
        assert_eq!(
            module.instruction(phi).unwrap().operands(),
            old_phi_slots[i]
        );
    }
    assert!(module.value(seven).unwrap().uses().is_empty());
    stable(&module);
}

#[test]
fn adding_parallel_cases_requires_identical_phi_values() {
    let mut module = llvm_parse::parse(PARALLEL).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[1];
    let y = function.arguments()[2];
    let join = function.blocks()[2];
    let phi = module.block(join).unwrap().instructions()[0];
    let switch = terminator(&module, 0);
    let three = module.add_integer_constant(Type::Integer(8), 3).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.append_switch_case(switch, three, join, &[(phi, y)]),
        Err(IrError::InvalidPhi)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(
        module.append_switch_case(switch, three, join, &[(phi, x)]),
        Ok(3)
    );
    let slots = module.instruction(phi).unwrap().operands();
    assert_eq!(slots.len(), 10);
    assert_eq!(module.operand(slots[8]).unwrap().value, Some(x));
    assert_eq!(module.instruction(switch).unwrap().operands().len(), 10);
    stable(&module);
}

#[test]
fn removing_the_last_edge_erases_phi_and_updates_debug_users_to_poison() {
    let source = r#"
define i32 @f(i8 %tag, i32 %x) {
entry:
  switch i8 %tag, label %exit [ i8 0, label %dead ]
dead:
  %p = phi i32 [ %x, %entry ]
  #dbg_value(i32 %p, !0, !DIExpression(), !0)
  %q = add i32 %p, 1
  ret i32 %q
exit:
  ret i32 0
}
!0 = !{}
"#;
    let mut module = llvm_parse::parse(source).unwrap();
    let dead = module.functions().next().unwrap().1.blocks()[1];
    let phi = module.block(dead).unwrap().instructions()[0];
    let result = module.instruction(phi).unwrap().result.unwrap();
    let switch = terminator(&module, 0);
    module.remove_switch_case(switch, 0).unwrap();
    assert!(matches!(module.value(result), Err(IrError::InvalidHandle)));
    assert!(module.instruction(phi).is_err());
    assert!(module.predecessors(dead).unwrap().is_empty());
    assert_eq!(module.instruction(switch).unwrap().operands().len(), 2);
    let output = stable(&module);
    assert!(output.contains("#dbg_value(i32 poison,"));
    assert!(output.contains("add i32 poison, 1"));
    assert_eq!(
        module.remove_switch_case(switch, 0),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(
        module.remove_switch_case(switch, usize::MAX),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(stable(&module), output);
}

#[test]
fn self_loop_case_addition_and_removal_keep_backedge_phi_handles() {
    let source = "define i32 @f(i8 %tag, i32 %x) {\nentry:\n  br label %body\nbody:\n  %p = phi i32 [ %x, %entry ]\n  %next = add i32 %p, 1\n  switch i8 %tag, label %exit []\nexit:\n  ret i32 %p\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let body = module.functions().next().unwrap().1.blocks()[1];
    let phi = module.block(body).unwrap().instructions()[0];
    let next = module.block(body).unwrap().instructions()[1];
    let next = module.instruction(next).unwrap().result.unwrap();
    let old_slots = module.instruction(phi).unwrap().operands().to_vec();
    let switch = terminator(&module, 1);
    let zero = module.add_integer_constant(Type::Integer(8), 0).unwrap();
    module
        .append_switch_case(switch, zero, body, &[(phi, next)])
        .unwrap();
    assert_eq!(module.predecessors(body).unwrap().len(), 2);
    stable(&module);
    module.remove_switch_case(switch, 0).unwrap();
    assert_eq!(module.instruction(phi).unwrap().operands(), old_slots);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_new_cases_and_phi_inputs_leave_the_module_unchanged() {
    let mut module = llvm_parse::parse(PARALLEL).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let tag = function.arguments()[0];
    let x = function.arguments()[1];
    let join = function.blocks()[2];
    let phi = module.block(join).unwrap().instructions()[0];
    let switch = terminator(&module, 0);
    let three = module.add_integer_constant(Type::Integer(8), 3).unwrap();
    let duplicate = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let wide = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let poison = module
        .add_constant_value(Type::Integer(8), Constant::Poison)
        .unwrap();
    let before = stable(&module);
    let uses = module.value(x).unwrap().uses().to_vec();
    for case in [tag, duplicate, wide, poison] {
        assert!(
            module
                .append_switch_case(switch, case, join, &[(phi, x)])
                .is_err()
        );
        assert_eq!(stable(&module), before);
        assert_eq!(module.value(x).unwrap().uses(), uses);
    }
    for inputs in [
        vec![],
        vec![(phi, x), (phi, x)],
        vec![(switch, x)],
        vec![(phi, tag)],
    ] {
        assert!(
            module
                .append_switch_case(switch, three, join, &inputs)
                .is_err()
        );
        assert_eq!(stable(&module), before);
        assert_eq!(module.value(x).unwrap().uses(), uses);
    }
    let foreign = llvm_parse::parse("define i32 @g(i32 %x) {\nentry:\n  ret i32 %x\n}\n").unwrap();
    let (_, f) = foreign.functions().next().unwrap();
    assert_eq!(
        module.append_switch_case(switch, three, f.blocks()[0], &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.append_switch_case(switch, three, join, &[(phi, f.arguments()[0])]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn malformed_existing_phi_edges_and_non_switch_instructions_are_rejected() {
    for incoming in ["[ 0, %entry ]", "[ 0, %entry ], [ 1, %entry ]"] {
        let source = format!(
            "define i32 @f(i8 %tag) {{\nentry:\n  switch i8 %tag, label %join [ i8 0, label %join ]\njoin:\n  %p = phi i32 {incoming}\n  ret i32 %p\n}}\n"
        );
        let mut module = llvm_parse::parse_module_unverified(&source).unwrap();
        let switch = terminator(&module, 0);
        let join = module.functions().next().unwrap().1.blocks()[1];
        let phi = module.block(join).unwrap().instructions()[0];
        let one = module.add_integer_constant(Type::Integer(8), 1).unwrap();
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        let before = llvm_print::print_module_unverified(&module).unwrap();
        assert_eq!(
            module.remove_switch_case(switch, 0),
            Err(IrError::InvalidPhi)
        );
        assert_eq!(
            module.append_switch_case(switch, one, join, &[(phi, zero)]),
            Err(IrError::InvalidPhi)
        );
        assert_eq!(
            llvm_print::print_module_unverified(&module).unwrap(),
            before
        );
        module.verify_links().unwrap();
    }
    let mut module = llvm_parse::parse("define void @f() {\nentry:\n  ret void\n}\n").unwrap();
    let ret = terminator(&module, 0);
    let entry = module.functions().next().unwrap().1.blocks()[0];
    let one = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.remove_switch_case(ret, 0),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(
        module.append_switch_case(ret, one, entry, &[]),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn boolean_cases_compare_by_value_and_cross_function_edges_are_rejected() {
    let source = "define void @f(i1 %tag) {\nentry:\n  switch i1 %tag, label %exit [ i1 true, label %exit ]\nexit:\n  ret void\n}\ndefine void @g() {\nentry:\n  ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let exit = module.functions().next().unwrap().1.blocks()[1];
    let other = module.functions().nth(1).unwrap().1.blocks()[0];
    let switch = terminator(&module, 0);
    let one = module.add_integer_constant(Type::Integer(1), 1).unwrap();
    let zero = module
        .add_constant_value(Type::Integer(1), Constant::Bool(false))
        .unwrap();
    let before = stable(&module);
    assert_eq!(
        module.append_switch_case(switch, one, exit, &[]),
        Err(IrError::InvalidSwitch)
    );
    assert_eq!(
        module.append_switch_case(switch, zero, other, &[]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(module.append_switch_case(switch, zero, exit, &[]), Ok(1));
    stable(&module);
}
