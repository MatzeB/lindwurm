// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{BlockId, IrError, Module, Opcode};
use llparse::llvm_transform::{form_lcssa, remove_trivial_phis, simplify_loop};
use llparse::{llvm_parse, llvm_print};
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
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
#[test]
fn preheader_latch_and_exit_groups_merge_phis_and_preserve_original_identities() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_groups.ll")).unwrap();
    let (header, exit) = (block(&module, "header"), block(&module, "exit"));
    let function = module.block(header).unwrap().parent;
    let order = module.function(function).unwrap().blocks().to_vec();
    let identities: Vec<_> = order
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .map(|id| (id, module.instruction(id).unwrap().result))
        .collect();
    let added = simplify_loop(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 3);
    assert_eq!(
        module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .filter(|b| !added.contains(b))
            .collect::<Vec<_>>(),
        order
    );
    assert_eq!(module.predecessors(header).unwrap(), [added[0], added[1]]);
    assert_eq!(
        module.predecessors(added[0]).unwrap(),
        [block(&module, "outside_a"), block(&module, "outside_b")]
    );
    assert_eq!(
        module.predecessors(added[1]).unwrap(),
        [block(&module, "left"), block(&module, "right")]
    );
    assert_eq!(
        module.predecessors(added[2]).unwrap(),
        [block(&module, "left"), block(&module, "right")]
    );
    assert_eq!(module.successors(added[0]).unwrap(), [header]);
    assert_eq!(module.successors(added[1]).unwrap(), [header]);
    assert_eq!(module.successors(added[2]).unwrap(), [exit]);
    for &new_block in &added {
        assert_eq!(module.block(new_block).unwrap().instructions().len(), 2);
        assert_eq!(
            module
                .instruction(module.block(new_block).unwrap().instructions()[0])
                .unwrap()
                .opcode,
            Opcode::Phi
        );
    }
    for (id, result) in identities {
        assert_eq!(module.instruction(id).unwrap().result, result);
    }
    let output = stable(&module);
    assert_eq!(simplify_loop(&mut module, header).unwrap(), Some(vec![]));
    assert_eq!(stable(&module), output);
    assert!(form_lcssa(&mut module, header).unwrap().is_some());
    stable(&module);
}

#[test]
fn existing_countdown_shared_exit_and_branching_entry_forms_prepare_correctly() {
    for (source, header_name, expected) in [
        (
            include_str!("../fixtures/strength_reduce_countdown.ll"),
            "loop",
            0,
        ),
        (
            include_str!("../fixtures/strength_reduce_branching_countdown.ll"),
            "loop",
            1,
        ),
        (
            include_str!("../fixtures/strength_reduce_exit_split.ll"),
            "body",
            1,
        ),
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let header = block(&module, header_name);
        assert_eq!(
            simplify_loop(&mut module, header).unwrap().unwrap().len(),
            expected
        );
        stable(&module);
        assert_eq!(simplify_loop(&mut module, header).unwrap(), Some(vec![]));
    }
}

#[test]
fn a_late_unsupported_exit_prevents_all_planned_preheader_and_exit_edits() {
    let mut module = llvm_parse::parse_module(include_str!(
        "../fixtures/loop_simplify_unsupported_exit.ll"
    ))
    .unwrap();
    let header = block(&module, "loop");
    let before = format!("{module:?}");
    assert_eq!(simplify_loop(&mut module, header).unwrap(), None);
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn foreign_non_loop_and_irreducible_headers_are_rejected_without_edits() {
    let source = "define void @f(i1 %c) {\nentry:\n br i1 %c, label %a, label %b\na:\n br label %b\nb:\n br i1 %c, label %a, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let other = llvm_parse::parse_module(source).unwrap();
    let before = stable(&module);
    assert_eq!(
        simplify_loop(&mut module, block(&other, "a")),
        Err(IrError::ForeignHandle)
    );
    for name in ["entry", "a", "b"] {
        let header = block(&module, name);
        assert_eq!(simplify_loop(&mut module, header).unwrap(), None);
    }
    assert_eq!(stable(&module), before);
}

#[test]
fn parallel_entry_and_latch_occurrences_become_single_header_edges() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_parallel_edges.ll"))
            .unwrap();
    let (entry, header, latch) = (
        block(&module, "entry"),
        block(&module, "header"),
        block(&module, "latch"),
    );
    let added = simplify_loop(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    assert_eq!(module.successors(entry).unwrap(), [added[0], added[0]]);
    assert_eq!(module.successors(latch).unwrap(), [added[1], added[1]]);
    assert_eq!(module.successors(added[0]).unwrap(), [header]);
    assert_eq!(module.successors(added[1]).unwrap(), [header]);
    assert_eq!(module.predecessors(header).unwrap(), [added[0], added[1]]);
    assert_eq!(simplify_loop(&mut module, header).unwrap(), Some(vec![]));
    stable(&module);
}

#[test]
fn indirect_edges_needing_preparation_decline_without_mutation() {
    let source = "define void @f(i1 %c) {\nentry:\n indirectbr ptr blockaddress(@f, %loop), [label %loop, label %exit]\nloop:\n br i1 %c, label %loop, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let header = block(&module, "loop");
    let before = stable(&module);
    assert_eq!(simplify_loop(&mut module, header).unwrap(), None);
    assert_eq!(stable(&module), before);
}

#[test]
fn prepared_multi_block_loops_feed_lcssa_and_temporary_phi_cleanup() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_lcssa.ll")).unwrap();
    let header = block(&module, "header");
    assert_eq!(
        simplify_loop(&mut module, header).unwrap().unwrap().len(),
        2
    );
    let prepared = stable(&module);
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    stable(&module);
    assert_eq!(remove_trivial_phis(&mut module, &added).unwrap(), 1);
    assert_eq!(stable(&module), prepared);
}

#[test]
#[ignore = "Pins loop preparation across invoke, callbr or landing-pad edges, which Python declines (`_movable`); removed for Python parity"]
fn shared_landingpad_exits_become_dedicated_without_replacing_exception_results() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_shared_unwind.ll"))
            .unwrap();
    let header = block(&module, "loop");
    let unwind = block(&module, "unwind");
    let function = module.block(header).unwrap().parent;
    let pad = module.block(unwind).unwrap().instructions()[0];
    let result = module.instruction(pad).unwrap().result.unwrap();
    let uses = module.value(result).unwrap().uses().to_vec();
    let order = module.function(function).unwrap().blocks().to_vec();
    let original: Vec<_> = order
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .map(|id| (id, module.instruction(id).unwrap().result))
        .collect();
    let added = simplify_loop(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 4);
    let loops = module.loop_info(function).unwrap();
    let natural = loops.loop_for_header(header).unwrap().unwrap();
    assert!(natural.preheader().is_some());
    assert!(natural.latch().is_some());
    assert!(natural.has_dedicated_exits());
    assert!(!natural.exit_blocks().contains(&unwind));
    assert_eq!(module.instruction(pad).unwrap().opcode, Opcode::Phi);
    assert_eq!(module.instruction(pad).unwrap().result, Some(result));
    assert_eq!(module.value(result).unwrap().uses(), uses);
    for (id, result) in original {
        assert_eq!(module.instruction(id).unwrap().result, result);
    }
    assert_eq!(
        module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .filter(|b| !added.contains(b))
            .collect::<Vec<_>>(),
        order
    );
    let prepared = stable(&module);
    assert_eq!(simplify_loop(&mut module, header).unwrap(), Some(vec![]));
    assert_eq!(stable(&module), prepared);
    assert!(form_lcssa(&mut module, header).unwrap().is_some());
    stable(&module);
}
