use llparse::llvm_ir::{BlockId, BlockItem, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/block_erasure.ll");
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .copied()
        .find(|&id| module.name_str(module.block(id).unwrap().value).unwrap() == Some(name))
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
fn batch_erasure_handles_block_and_ssa_cycles_with_stable_surviving_handles() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = module.functions().next().unwrap().0;
    let entry = block(&module, "entry");
    let exit = block(&module, "exit");
    let a = block(&module, "dead_a");
    let b = block(&module, "dead_b");
    let labels = [
        module.block(a).unwrap().value,
        module.block(b).unwrap().value,
    ];
    let instructions: Vec<_> = [a, b]
        .into_iter()
        .flat_map(|id| module.block(id).unwrap().instructions())
        .copied()
        .collect();
    let results: Vec<_> = instructions
        .iter()
        .filter_map(|&id| module.instruction(id).unwrap().result)
        .collect();
    let operands: Vec<_> = instructions
        .iter()
        .flat_map(|&id| module.instruction(id).unwrap().operands())
        .copied()
        .collect();
    let record = module
        .block(b)
        .unwrap()
        .items()
        .iter()
        .find_map(|item| {
            if let BlockItem::DebugRecord(id) = *item {
                Some(id)
            } else {
                None
            }
        })
        .unwrap();
    let record_operands = module.debug_record(record).unwrap().operands().to_vec();
    assert_eq!(module.erase_blocks(&[b, a, b]).unwrap(), 2);
    assert_eq!(module.function(f).unwrap().blocks(), &[entry, exit]);
    for id in [a, b] {
        assert!(matches!(module.block(id), Err(IrError::InvalidHandle)));
    }
    for value in labels.into_iter().chain(results) {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    for id in instructions {
        assert!(matches!(
            module.instruction(id),
            Err(IrError::InvalidHandle)
        ));
    }
    for id in operands.into_iter().chain(record_operands) {
        assert!(matches!(module.operand(id), Err(IrError::InvalidHandle)));
    }
    assert!(matches!(
        module.debug_record(record),
        Err(IrError::InvalidHandle)
    ));
    let printed = stable(&module);
    assert!(!printed.contains("dead_a"));
    assert!(!printed.contains("#dbg_value"));
    // New allocations do not revive old handles or collide with old names.
    let fresh = module.append_block(f, Some("dead_a".into())).unwrap();
    assert_ne!(fresh, a);
    let ret = module
        .append_instruction(fresh, Opcode::Ret, None, 1)
        .unwrap();
    let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    module
        .set_operand(module.instruction(ret).unwrap().operands()[0], seven)
        .unwrap();
    stable(&module);
}

#[test]
fn splits_edge_edits_and_construction_work_after_erased_arena_slots() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let a = block(&module, "dead_a");
    let b = block(&module, "dead_b");
    module.erase_blocks(&[a, b]).unwrap();
    let entry = block(&module, "entry");
    let exit = block(&module, "exit");
    let ret = module.block(exit).unwrap().instructions()[0];
    let split = module
        .split_block_before(ret, Some("split".into()))
        .unwrap();
    let edge = module.split_edge(entry, 0, Some("edge".into())).unwrap();
    assert_eq!(module.successors(entry).unwrap(), [edge]);
    assert_eq!(module.successors(edge).unwrap(), [exit]);
    assert_eq!(module.successors(exit).unwrap(), [split]);
    assert_eq!(module.block(split).unwrap().instructions(), &[ret]);
    stable(&module);
    assert!(matches!(
        module.append_instruction(a, Opcode::Unreachable, None, 0),
        Err(IrError::InvalidHandle)
    ));
}

#[cfg(debug_assertions)]
#[test]
fn external_edges_entry_and_foreign_or_stale_ids_fail_before_any_mutation() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let entry = block(&module, "entry");
    let exit = block(&module, "exit");
    let a = block(&module, "dead_a");
    let b = block(&module, "dead_b");
    let before = stable(&module);
    assert_eq!(module.erase_block(a), Err(IrError::LiveUses));
    assert_eq!(module.erase_block(exit), Err(IrError::LiveUses));
    assert_eq!(
        module.erase_blocks(&[a, b, entry]),
        Err(IrError::InvalidEntryBlock)
    );
    let mut other = Module::new();
    let f = other.add_function("other");
    let foreign = other.append_block(f, None).unwrap();
    assert_eq!(
        module.erase_blocks(&[a, b, foreign]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(module.erase_blocks(&[]).unwrap(), 0);
    module.erase_blocks(&[a, b]).unwrap();
    let after = stable(&module);
    assert_eq!(module.erase_blocks(&[exit, a]), Err(IrError::InvalidHandle));
    assert_eq!(stable(&module), after);
}

#[test]
fn external_result_metadata_wrapper_and_blockaddress_uses_are_preserved_on_failure() {
    for source in [
        SOURCE.replace(
            "exit:\n",
            "external_user:\n  %outside = add i32 %b, 1\n  ret i32 %outside\nexit:\n",
        ),
        SOURCE.replace("#dbg_value(i32 0,", "#dbg_value(i32 %b,"),
        format!("{SOURCE}\n@address = global ptr blockaddress(@f, %dead_a)\n"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let a = block(&module, "dead_a");
        let b = block(&module, "dead_b");
        let before = stable(&module);
        let old_uses = module.value_uses(module.block(a).unwrap().value).unwrap();
        assert_eq!(module.erase_blocks(&[a, b]), Err(IrError::LiveUses));
        assert_eq!(
            module.value_uses(module.block(a).unwrap().value).unwrap(),
            old_uses
        );
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn caller_can_repair_surviving_phi_edges_before_erasing_the_dead_region() {
    let source = SOURCE.replace(
        "  ret i32 7",
        "  %merged = phi i32 [ 7, %entry ], [ %b, %dead_b ]\n  ret i32 %merged",
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let a = block(&module, "dead_a");
    let b = block(&module, "dead_b");
    let before = stable(&module);
    assert_eq!(module.erase_blocks(&[a, b]), Err(IrError::LiveUses));
    assert_eq!(stable(&module), before);
    module.select_successor(b, 0).unwrap();
    assert_eq!(module.erase_blocks(&[a, b]).unwrap(), 2);
    let exit = block(&module, "exit");
    let phi = module.block(exit).unwrap().instructions()[0];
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
fn batches_can_span_functions_and_remove_empty_blocks_under_construction() {
    let source = format!(
        "{SOURCE}\ndefine void @g() {{\ngentry:\n  ret void\ngdead:\n  br label %gdead\n}}\n"
    );
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let f = module.functions().next().unwrap().0;
    let g = module.functions().nth(1).unwrap().0;
    let a = block(&module, "dead_a");
    let b = block(&module, "dead_b");
    let gdead = block(&module, "gdead");
    assert_eq!(module.erase_blocks(&[a, gdead, b]).unwrap(), 3);
    assert_eq!(module.function(f).unwrap().blocks().len(), 2);
    assert_eq!(
        module.function(g).unwrap().blocks(),
        &[block(&module, "gentry")]
    );
    stable(&module);
    let empty = module.append_block(f, Some("unfinished".into())).unwrap();
    module.erase_block(empty).unwrap();
    assert!(matches!(module.block(empty), Err(IrError::InvalidHandle)));
    stable(&module);
}
