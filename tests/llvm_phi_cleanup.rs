use llparse::llvm_ir::{InstructionId, IrError, Module, Opcode, OperandOwner};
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
    let source = "define i32 @f(i1 %c, i32 %x) {\nentry:\n br label %loop\nloop:\n %a = phi i32 [%x, %entry], [%a, %loop]\n br i1 %c, label %loop, label %exit\nexit:\n ret i32 %a, !custom !{i32 %a}\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let root = phis(&module)[0];
    let result = module.instruction(root).unwrap().result.unwrap();
    let metadata_slot = module
        .value_uses(result)
        .unwrap()
        .into_iter()
        .find(|use_| matches!(use_.owner, OperandOwner::Metadata(_)))
        .unwrap()
        .operand;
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
