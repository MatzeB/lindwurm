use llparse::llvm_ir::{
    DebugNodeKind, InstructionId, IrError, MetadataAsValueData, MetadataNodeData, MetadataValue,
    Module, Opcode, OperandId, OperandOwner, ValueId,
};
use llparse::llvm_passes::{form_lcssa, remove_trivial_phis};
use llparse::{llvm_parse, llvm_print};

fn phis(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| {
            f.blocks()
                .iter()
                .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        })
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::Phi)
        .collect()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
    output
}
const CASCADE: &str = "define i32 @f(i1 %condition, i32 %x) {\nentry:\n br i1 %condition, label %left, label %right\nleft:\n %a = phi i32 [%x, %entry]\n br label %join\nright:\n br label %join\njoin:\n %b = phi i32 [%a, %left], [%x, %right]\n ret i32 %b\n}\n";

// DIArgList/MetadataAsValue can track local values; ordinary MDNodes cannot.
fn metadata_user(module: &mut Module, value: ValueId) -> OperandId {
    let function = module.value_function(value).unwrap().unwrap();
    let ty = module.value(value).unwrap().ty.clone();
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    module
        .rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Specialized {
                kind: DebugNodeKind::ArgumentList,
                fields: vec![(None, MetadataValue::TypedValue { ty, operand: slot })],
            },
            &[(slot, value)],
        )
        .unwrap();
    module
        .add_metadata_as_value(Some(function), MetadataAsValueData::Node(node))
        .unwrap();
    slot
}

#[test]
fn selected_users_are_revisited_to_a_fixed_point_even_in_reverse_order() {
    let mut module = llvm_parse::parse_module(CASCADE).unwrap();
    let mut roots = phis(&module);
    roots.reverse();
    roots.push(roots[0]); // duplicate roots count once
    let function = module.functions().next().unwrap().1;
    let x = function.arguments()[1];
    let ret = module.block(function.blocks()[3]).unwrap().instructions()[1];
    let slot = module.instruction(ret).unwrap().operands()[0];
    assert_eq!(remove_trivial_phis(&mut module, &roots).unwrap(), 2);
    assert!(phis(&module).is_empty());
    assert_eq!(module.operand(slot).unwrap().value, Some(x));
    for id in roots {
        assert!(matches!(
            module.instruction(id),
            Err(IrError::InvalidHandle)
        ));
    }
    stable(&module);
}

#[test]
fn phis_outside_the_selected_set_survive_even_if_they_become_trivial() {
    let mut module = llvm_parse::parse_module(CASCADE).unwrap();
    let roots = phis(&module);
    assert_eq!(remove_trivial_phis(&mut module, &roots[..1]).unwrap(), 1);
    assert_eq!(phis(&module), roots[1..]);
    assert_eq!(remove_trivial_phis(&mut module, &roots[1..]).unwrap(), 1);
    stable(&module);
}

#[test]
fn self_incomings_and_metadata_uses_are_replaced_before_erasure() {
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n br label %loop\nloop:\n %a = phi i32 [%x, %entry], [%a, %loop]\n br i1 %c, label %loop, label %exit\nexit:\n ret i32 %a\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let root = phis(&module)[0];
    let result = module.instruction(root).unwrap().result.unwrap();
    let metadata_slot = metadata_user(&mut module, result);
    let x = module.functions().next().unwrap().1.arguments()[1];
    assert_eq!(remove_trivial_phis(&mut module, &[root]).unwrap(), 1);
    assert_eq!(module.operand(metadata_slot).unwrap().value, Some(x));
    assert_eq!(module.value_uses(result), Err(IrError::InvalidHandle));
    stable(&module);
}

#[test]
fn empty_all_self_and_distinct_incoming_phis_remain_unchanged() {
    let source = "define void @f() {\nentry:\n ret void\ndead:\n %self = phi i32 [%self, %dead]\n br label %dead\nempty:\n %emptyvalue = phi i32\n ret void\n}\n";
    for source in [source, CASCADE] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let roots = phis(&module);
        let selected = if source == CASCADE {
            &roots[1..]
        } else {
            roots.as_slice()
        };
        let before = stable(&module);
        assert_eq!(remove_trivial_phis(&mut module, selected).unwrap(), 0);
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn lcssa_exit_phis_can_be_cleaned_without_erasing_original_loop_phis() {
    let source = include_str!("fixtures/strength_reduce_lcssa.ll");
    let mut module = llvm_parse::parse_module(source).unwrap();
    let original = stable(&module);
    let roots = phis(&module);
    let header = module.instruction(roots[0]).unwrap().parent;
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    assert_eq!(remove_trivial_phis(&mut module, &added).unwrap(), 1);
    assert_eq!(phis(&module), roots);
    assert_eq!(stable(&module), original);
}

#[test]
fn invalid_candidates_are_checked_before_any_valid_candidate_is_folded() {
    let mut module = llvm_parse::parse_module(CASCADE).unwrap();
    let other = llvm_parse::parse_module(CASCADE).unwrap();
    let roots = phis(&module);
    let before = stable(&module);
    assert_eq!(
        remove_trivial_phis(&mut module, &[roots[0], phis(&other)[0]]),
        Err(IrError::ForeignHandle)
    );
    let terminator = module
        .block(module.instruction(roots[0]).unwrap().parent)
        .unwrap()
        .instructions()[1];
    assert_eq!(
        remove_trivial_phis(&mut module, &[roots[0], terminator]),
        Err(IrError::InvalidPhi)
    );
    assert_eq!(stable(&module), before);
}

const CYCLE: &str = r#"define i32 @f(i1 %c, i32 %x, i32 %y) {
entry:
 br label %loop
loop:
 %a = phi i32 [%x, %entry], [%b, %loop]
 %b = phi i32 [%x, %entry], [%a, %loop]
 br i1 %c, label %loop, label %exit
exit:
 ret i32 %a
}
"#;

#[test]
fn mutually_dependent_phis_fold_all_ordinary_and_metadata_uses() {
    let mut module = llvm_parse::parse_module(CYCLE).unwrap();
    let roots = phis(&module);
    let result = module.instruction(roots[1]).unwrap().result.unwrap();
    metadata_user(&mut module, result);
    let x = module.functions().next().unwrap().1.arguments()[1];
    let slots: Vec<_> = roots
        .iter()
        .flat_map(|&id| {
            module
                .value_uses(module.instruction(id).unwrap().result.unwrap())
                .unwrap()
        })
        .filter(|use_| !matches!(use_.owner, OperandOwner::Instruction(id) if roots.contains(&id)))
        .map(|use_| use_.operand)
        .collect();
    assert_eq!(slots.len(), 2);
    assert_eq!(remove_trivial_phis(&mut module, &roots).unwrap(), 2);
    for slot in slots {
        assert_eq!(module.operand(slot).unwrap().value, Some(x));
    }
    for id in roots {
        assert!(matches!(
            module.instruction(id),
            Err(IrError::InvalidHandle)
        ));
    }
    stable(&module);
}

#[test]
fn partial_cycles_distinct_roots_and_sourceless_cycles_remain_intact() {
    let distinct = CYCLE.replace("%b = phi i32 [%x", "%b = phi i32 [%y");
    let sourceless = r#"define void @f(i1 %condition) {
entry:
 ret void
dead:
 %a = phi i32 [%b, %dead], [%c, %latch]
 %b = phi i32 [%c, %dead], [%a, %latch]
 %c = phi i32 [%a, %dead], [%b, %latch]
 br i1 %condition, label %dead, label %latch
latch:
 br label %dead
}
"#;
    for (source, partial) in [
        (CYCLE, true),
        (distinct.as_str(), false),
        (sourceless, false),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let roots = phis(&module);
        let before = stable(&module);
        let selected = if partial { &roots[..1] } else { &roots[..] };
        assert_eq!(remove_trivial_phis(&mut module, selected).unwrap(), 0);
        assert_eq!(phis(&module), roots);
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn component_dependencies_fold_in_either_candidate_order_and_revisit_users() {
    let source = r#"define i32 @f(i1 %c, i32 %x) {
entry:
 br label %loop
loop:
 %a = phi i32 [%x, %entry], [%b, %loop]
 %b = phi i32 [%x, %entry], [%a, %loop]
 %d = phi i32 [%x, %entry], [%e, %loop]
 %e = phi i32 [%x, %entry], [%d, %loop]
 br i1 %c, label %loop, label %second
second:
 %g = phi i32 [%a, %loop], [%h, %second]
 %h = phi i32 [%d, %loop], [%g, %second]
 br i1 %c, label %second, label %exit
exit:
 %user = phi i32 [%g, %second]
 ret i32 %user
}
"#;
    for reverse in [false, true] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let mut roots = phis(&module);
        assert_eq!(roots.len(), 7);
        if reverse {
            roots.reverse();
        }
        assert_eq!(remove_trivial_phis(&mut module, &roots).unwrap(), 7);
        assert!(phis(&module).is_empty());
        let text = stable(&module);
        assert!(text.contains("ret i32 %x"));
    }
}

#[test]
fn cyclic_lcssa_boundaries_cleanup_to_original_ir() {
    let source = r#"define i32 @f(i32 %which, i1 %c) {
entry:
 br label %loop
loop:
 %i = phi i32 [0, %entry], [%next, %loop]
 %next = add i32 %i, 1
 switch i32 %which, label %loop [i32 0, label %a i32 1, label %b]
a:
 br i1 %c, label %b, label %exit_a
b:
 br i1 %c, label %a, label %exit_b
exit_a:
 ret i32 %next
exit_b:
 ret i32 %next
}
"#;
    let mut module = llvm_parse::parse_module(source).unwrap();
    let original = stable(&module);
    let roots = phis(&module);
    let header = module.instruction(roots[0]).unwrap().parent;
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    let function = module.block(header).unwrap().parent;
    assert_eq!(
        module
            .loop_info(function)
            .unwrap()
            .is_lcssa_form(header)
            .unwrap(),
        Some(true)
    );
    stable(&module);
    assert_eq!(remove_trivial_phis(&mut module, &added).unwrap(), 2);
    assert_eq!(phis(&module), roots);
    assert_eq!(stable(&module), original);
}

#[test]
fn generated_uniform_rings_fold_without_leaving_stale_uses() {
    for size in [2, 3, 8, 31, 64] {
        let mut source =
            String::from("define i32 @f(i1 %c, i32 %x) {\nentry:\n br label %loop\nloop:\n");
        for i in 0..size {
            source.push_str(&format!(
                " %p{i} = phi i32 [%x, %entry], [%p{}, %loop]\n",
                (i + 1) % size
            ));
        }
        source.push_str(" br i1 %c, label %loop, label %exit\nexit:\n ret i32 %p0\n}\n");
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let mut roots = phis(&module);
        roots.reverse();
        assert_eq!(remove_trivial_phis(&mut module, &roots).unwrap(), size);
        assert!(phis(&module).is_empty());
        assert!(stable(&module).contains("ret i32 %x"));
    }
}

#[test]
fn cyclic_cleanup_keeps_unselected_users_and_their_operand_handles() {
    let source = CYCLE.replace(
        "exit:\n ret i32 %a",
        "exit:\n %keep = phi i32 [%a, %loop]\n ret i32 %keep",
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let roots = phis(&module);
    let keep = roots[2];
    let slot = module
        .instruction(keep)
        .unwrap()
        .phi_incomings()
        .unwrap()
        .next()
        .unwrap()
        .value;
    let x = module.functions().next().unwrap().1.arguments()[1];
    assert_eq!(remove_trivial_phis(&mut module, &roots[..2]).unwrap(), 2);
    assert_eq!(phis(&module), vec![keep]);
    assert_eq!(module.operand(slot).unwrap().value, Some(x));
    stable(&module);
}
