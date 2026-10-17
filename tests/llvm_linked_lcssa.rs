use llparse::llvm_ir::{BlockId, Module, Opcode, ValueKind};
use llparse::llvm_passes::form_lcssa;
use llparse::llvm_passes::syntax::form_simple_lcssa;
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("fixtures/strength_reduce_lcssa.ll");
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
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
fn unnamed(mut module: Module) -> String {
    let values: Vec<_> = module
        .functions()
        .flat_map(|(_, f)| {
            f.arguments()
                .iter()
                .copied()
                .chain(f.blocks().iter().flat_map(|&b| {
                    let block = module.block(b).unwrap();
                    std::iter::once(block.value).chain(
                        block
                            .instructions()
                            .iter()
                            .filter_map(|&i| module.instruction(i).unwrap().result),
                    )
                }))
        })
        .collect();
    for value in values {
        module.set_name(value, None).unwrap();
    }
    stable(&module)
}
#[test]
fn matches_legacy_on_one_and_two_escaping_values_and_keeps_original_handles() {
    for source in [
        SOURCE.to_owned(),
        SOURCE.replace("%r = mul i64 %i.next, 7", "%r = add i64 %i.next, %x"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let header = block(&module, "loop");
        let function = module.block(header).unwrap().parent;
        let before: Vec<_> = module
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
            .map(|id| {
                let instruction = module.instruction(id).unwrap();
                (id, instruction.result, instruction.operands().to_vec())
            })
            .collect();
        let added = form_lcssa(&mut module, header).unwrap().unwrap();
        assert!(!added.is_empty());
        for (id, result, operands) in before {
            let instruction = module.instruction(id).unwrap();
            assert_eq!(instruction.result, result);
            assert_eq!(instruction.operands(), operands);
        }
        let output = stable(&module);
        assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
        assert_eq!(stable(&module), output);
        let mut legacy = llvm_parse::syntax::parse(&source).unwrap();
        let function = legacy
            .items
            .iter_mut()
            .find_map(|item| match item {
                llparse::llvm_ir::syntax::Item::Function(f) => Some(f),
                _ => None,
            })
            .unwrap();
        assert_eq!(form_simple_lcssa(function), Some(true));
        let expected =
            llvm_parse::parse_module(&llvm_print::syntax::print_module(&legacy)).unwrap();
        assert_eq!(unnamed(module), unnamed(expected));
    }
}

const MULTI: &str = include_str!("fixtures/lcssa_multi_block.ll");
#[test]
fn multi_block_loop_adds_phis_beside_existing_ones_and_keeps_loop_edge_uses() {
    let mut module = llvm_parse::parse_module(MULTI).unwrap();
    let header = block(&module, "header");
    let latch = block(&module, "latch");
    let exit = block(&module, "exit");
    let next = module
        .instruction(module.block(header).unwrap().instructions()[1])
        .unwrap()
        .result
        .unwrap();
    let existing = module.block(exit).unwrap().instructions()[0];
    let original = module.instruction(existing).unwrap().operands().to_vec();
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    let phi = module.instruction(added[0]).unwrap();
    let pair = phi.phi_incomings().unwrap().next().unwrap();
    assert_eq!(module.operand(pair.value).unwrap().value, Some(next));
    assert_eq!(
        module.operand(pair.predecessor).unwrap().value,
        Some(module.block(latch).unwrap().value)
    );
    assert_eq!(module.instruction(existing).unwrap().operands(), original);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    stable(&module);
}

const EXITS: &str = include_str!("fixtures/lcssa_multiple_exits.ll");
#[test]
fn multiple_dedicated_exits_preserve_parallel_edge_multiplicity() {
    let mut module = llvm_parse::parse_module(EXITS).unwrap();
    let header = block(&module, "loop");
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    let a = block(&module, "a");
    let phi = module
        .instruction(module.block(a).unwrap().instructions()[0])
        .unwrap();
    assert_eq!(phi.opcode, Opcode::Phi);
    assert_eq!(phi.phi_incomings().unwrap().len(), 2);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    stable(&module);
}

#[test]
fn downstream_phi_inputs_are_rewritten_on_their_outside_edges() {
    let source = EXITS.replace("a:\n ret i32 %next\nb:\n ret i32 %next", "a:\n br label %join\nb:\n br label %join\njoin:\n %r = phi i32 [%next, %a], [%next, %b]\n ret i32 %r");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    let join = block(&module, "join");
    for pair in module
        .instruction(module.block(join).unwrap().instructions()[0])
        .unwrap()
        .phi_incomings()
        .unwrap()
    {
        let value = module.operand(pair.value).unwrap().value.unwrap();
        assert!(
            matches!(module.value(value).unwrap().kind, ValueKind::Instruction(id) if added.contains(&id))
        );
    }
    stable(&module);
}

#[test]
fn required_merges_are_reconstructed_and_cleanup_reaches_a_fixed_point() {
    let source = EXITS.replace("a:\n ret i32 %next\nb:\n ret i32 %next", "a:\n %early = add i32 %next, 1\n br label %join\nb:\n br label %join\njoin:\n ret i32 %next");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let before = stable(&module);
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 3);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    llparse::llvm_passes::remove_trivial_phis(&mut module, &added).unwrap();
    assert_eq!(stable(&module), before);
    let source = EXITS.replace("b:\n ret i32 %next", "b:\n br label %a");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let header = block(&module, "loop");
    let before = stable(&module);
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 2);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    llparse::llvm_passes::remove_trivial_phis(&mut module, &added).unwrap();
    assert_eq!(stable(&module), before);
}

#[test]
fn unreachable_uses_and_debug_names_do_not_require_exit_phis() {
    let source = EXITS.replace("ret i32 %next", "ret i32 0");
    let source = format!(
        "{}dead:\n ret i32 %next\n}}\n",
        source.strip_suffix("}\n").unwrap()
    );
    let module = llvm_parse::parse_module(&source).unwrap();
    let mut module = llvm_parse::parse_module(&unnamed(module)).unwrap();
    let header = module.functions().next().unwrap().1.blocks()[1];
    let before = stable(&module);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    assert_eq!(stable(&module), before);
}

#[test]
fn foreign_headers_are_rejected_and_non_loop_headers_decline() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let before = stable(&module);
    assert_eq!(
        form_lcssa(&mut module, block(&other, "loop")),
        Err(llparse::llvm_ir::IrError::ForeignHandle)
    );
    let entry = block(&module, "entry");
    assert_eq!(form_lcssa(&mut module, entry).unwrap(), None);
    assert_eq!(stable(&module), before);
}

#[test]
fn invoke_results_close_through_phis_on_the_normal_exit_edge() {
    let mut module =
        llvm_parse::parse_module(include_str!("fixtures/lcssa_invoke_result.ll")).unwrap();
    let header = block(&module, "loop");
    let exit = block(&module, "exit");
    let invoke = module.block(header).unwrap().instructions()[0];
    let original = module.instruction(invoke).unwrap().result.unwrap();
    let ret = module.block(exit).unwrap().instructions()[0];
    let ret_slot = module.instruction(ret).unwrap().operands()[0];
    let added = form_lcssa(&mut module, header).unwrap().unwrap();
    assert_eq!(added.len(), 1);
    let phi = module.instruction(added[0]).unwrap();
    let pair = phi.phi_incomings().unwrap().next().unwrap();
    assert_eq!(module.operand(pair.value).unwrap().value, Some(original));
    assert_eq!(
        module.operand(pair.predecessor).unwrap().value,
        Some(module.block(header).unwrap().value)
    );
    assert_eq!(module.operand(ret_slot).unwrap().value, phi.result);
    assert_eq!(form_lcssa(&mut module, header).unwrap(), Some(vec![]));
    stable(&module);
}
