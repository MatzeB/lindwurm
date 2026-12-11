// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::hash::{HashMap, HashSet};
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{BlockId, InstructionData, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

#[test]
fn frontiers_find_loop_and_merge_phis_with_live_in_pruning() {
    let module = llvm_parse::parse_module(
        "define void @f(i1 %c) {\n\
        entry:\nbr label %header\n\
        header:\nbr i1 %c, label %left, label %right\n\
        left:\nbr label %merge\nright:\nbr label %merge\n\
        merge:\nbr i1 %c, label %header, label %exit\n\
        exit:\nret void\ndead:\nbr label %merge\n}\n",
    )
    .unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [entry, header, left, right, merge, exit, dead] = <[_; 7]>::try_from(f.blocks()).unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    let info = module.dominance_info(function).unwrap();
    for (block, expected) in [
        (entry, vec![]),
        (header, vec![header]),
        (left, vec![merge]),
        (right, vec![merge]),
        (merge, vec![header]),
        (exit, vec![]),
        (dead, vec![]),
    ] {
        assert_eq!(info.dominance_frontier(block).unwrap(), expected);
    }
    assert_eq!(
        info.iterated_dominance_frontier(&[left], None).unwrap(),
        [header, merge]
    );
    assert_eq!(
        info.iterated_dominance_frontier(&[left, left, dead], None)
            .unwrap(),
        [header, merge]
    );
    assert_eq!(
        info.iterated_dominance_frontier(&[left], Some(&[merge]))
            .unwrap(),
        [merge]
    );
    // Pruning the intermediate merge also prevents propagation to the header.
    assert!(
        info.iterated_dominance_frontier(&[left], Some(&[header]))
            .unwrap()
            .is_empty()
    );
    assert!(
        info.iterated_dominance_frontier(&[left], Some(&[]))
            .unwrap()
            .is_empty()
    );
    assert!(
        info.iterated_dominance_frontier(&[], None)
            .unwrap()
            .is_empty()
    );
    assert_eq!(llvm_print::print_module(&module).unwrap(), text);
}

#[test]
fn queries_ignore_parallel_edges_and_follow_layout_after_reordering() {
    let mut module = llvm_parse::parse_module(
        "define void @f(i32 %x) {\n\
        entry:\nswitch i32 %x, label %left [i32 0, label %left i32 1, label %right]\n\
        left:\nswitch i32 %x, label %join [i32 0, label %join]\n\
        right:\nbr label %join\njoin:\nbr label %entry2\n\
        entry2:\nbr i1 true, label %left, label %exit\nexit:\nret void\n}\n",
    )
    .unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [entry, left, right, join, entry2, exit] = <[_; 6]>::try_from(f.blocks()).unwrap();
    let info = module
        .control_flow_graph(function)
        .unwrap()
        .dominance_info()
        .unwrap();
    assert_eq!(info.dominance_frontier(left).unwrap(), [join]);
    assert_eq!(
        info.iterated_dominance_frontier(&[right], None).unwrap(),
        [left, join]
    );
    module
        .set_block_order(function, &[entry, exit, entry2, join, right, left])
        .unwrap();
    let info = module.dominance_info(function).unwrap();
    assert_eq!(
        info.iterated_dominance_frontier(&[right], None).unwrap(),
        [join, left]
    );
    module.verify().unwrap();
}

#[cfg(debug_assertions)]
#[test]
fn scope_checks_apply_even_to_unused_live_in_blocks_and_empty_seeds() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let g = module.add_function("g");
    let other = module.append_block(g, None).unwrap();
    let mut foreign = Module::new();
    let foreign_f = foreign.add_function("foreign");
    let foreign_block = foreign.append_block(foreign_f, None).unwrap();
    let info = module.dominance_info(f).unwrap();
    assert!(info.dominator_tree().is_none());
    assert!(
        info.iterated_dominance_frontier(&[], None)
            .unwrap()
            .is_empty()
    );
    assert_eq!(info.dominance_frontier(other), Err(IrError::CrossFunction));
    assert_eq!(
        info.dominance_frontier(foreign_block),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        info.iterated_dominance_frontier(&[other], None),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.iterated_dominance_frontier(&[], Some(&[foreign_block])),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn placement_results_drive_native_phi_construction_and_operand_repair() {
    use llparse::llvm_ir::FastMathFlags;
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i1 %c) {\n\
        entry:\nbr i1 %c, label %left, label %right\n\
        left:\n%x = add i32 1, 2\nbr label %merge\n\
        right:\n%y = add i32 3, 4\nbr label %merge\n\
        merge:\nret i32 0\n}\n",
    )
    .unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [_, left, right, merge] = <[_; 4]>::try_from(f.blocks()).unwrap();
    let definitions: Vec<_> = [left, right]
        .iter()
        .map(|&b| {
            module
                .instruction(module.block(b).unwrap().instructions()[0])
                .unwrap()
                .result
                .unwrap()
        })
        .collect();
    let placements = module
        .dominance_info(function)
        .unwrap()
        .iterated_dominance_frontier(&[left, right], Some(&[merge]))
        .unwrap();
    assert_eq!(placements, [merge]);
    let ret = module.block(placements[0]).unwrap().instructions()[0];
    let operands = [
        definitions[0],
        module.block(left).unwrap().value,
        definitions[1],
        module.block(right).unwrap().value,
    ];
    let phi = module
        .insert_instruction_with_operands_before(
            ret,
            Opcode::Phi,
            Some((TypeRef::I32, None)),
            InstructionData::Phi(FastMathFlags::default()),
            &operands,
        )
        .unwrap();
    let result = module.instruction(phi).unwrap().result.unwrap();
    let return_slot = module.instruction(ret).unwrap().operands()[0];
    module.set_operand(return_slot, result).unwrap();
    module.verify().unwrap();
    assert!(module.value(definitions[0]).unwrap().uses().len() == 1);
    assert!(module.value(definitions[1]).unwrap().uses().len() == 1);
    let text = llvm_print::print_module(&module).unwrap();
    assert!(text.contains("phi i32"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

// Removing a block provides an independent dominance oracle, without using
// the dominator tree or the frontier traversal under test.
fn reachable(edges: &[Vec<usize>], omitted: Option<usize>) -> HashSet<usize> {
    let mut seen = HashSet::default();
    let mut pending = vec![0];
    while let Some(block) = pending.pop() {
        if Some(block) != omitted && seen.insert(block) {
            pending.extend_from_slice(&edges[block]);
        }
    }
    seen
}

#[test]
fn exhaustive_small_cfgs_match_definition_based_frontier_and_idf_oracles() {
    for mask in 0..512 {
        let mut edges = vec![vec![1, 2], vec![], vec![], vec![]];
        for (source, targets) in edges.iter_mut().enumerate().skip(1) {
            for target in 1..4 {
                if mask & (1 << ((source - 1) * 3 + target - 1)) != 0 {
                    targets.push(target);
                }
            }
        }
        let mut module = Module::new();
        let function = module.add_function("f");
        let selector = module
            .add_argument(function, Type::Integer(32), None)
            .unwrap();
        let condition = module
            .add_argument(function, Type::Integer(1), None)
            .unwrap();
        let blocks: Vec<_> = (0..4)
            .map(|_| module.append_block(function, None).unwrap())
            .collect();
        let values: Vec<_> = blocks
            .iter()
            .map(|&b| module.block(b).unwrap().value)
            .collect();
        for (index, &block) in blocks.iter().enumerate() {
            let (opcode, mut operands) = match edges[index].as_slice() {
                [] => (Opcode::Ret, vec![]),
                [target] => (Opcode::Br, vec![values[*target]]),
                [a, b] if index == 0 => (Opcode::Br, vec![condition, values[*a], values[*b]]),
                [first, ..] => (Opcode::Switch, vec![selector, values[*first]]),
            };
            if opcode == Opcode::Switch {
                for (case, &target) in edges[index].iter().enumerate().skip(1) {
                    let constant = module
                        .add_integer_constant(Type::Integer(32), case)
                        .unwrap();
                    operands.extend([constant, values[target]]);
                }
            }
            module
                .append_instruction_with_operands(
                    block,
                    opcode,
                    None,
                    InstructionData::Plain,
                    &operands,
                )
                .unwrap();
        }
        module.verify().unwrap();
        let live = reachable(&edges, None);
        let without: Vec<_> = (0..4).map(|b| reachable(&edges, Some(b))).collect();
        let dominates = |a: usize, b: usize| live.contains(&b) && !without[a].contains(&b);
        let frontiers: HashMap<_, Vec<_>> = (0..4)
            .map(|source| {
                let members = (0..4)
                    .filter(|&target| {
                        live.contains(&source)
                            && live.contains(&target)
                            && !(source != target && dominates(source, target))
                            && (0..4).any(|predecessor| {
                                live.contains(&predecessor)
                                    && edges[predecessor].contains(&target)
                                    && dominates(source, predecessor)
                            })
                    })
                    .collect();
                (source, members)
            })
            .collect();
        let info = module.dominance_info(function).unwrap();
        for (source, &block) in blocks.iter().enumerate() {
            let expected: Vec<_> = frontiers[&source].iter().map(|&b| blocks[b]).collect();
            assert_eq!(
                info.dominance_frontier(block).unwrap(),
                expected,
                "mask {mask}, block {source}"
            );
        }
        for definitions in 0..16 {
            let seeds: Vec<BlockId> = (0..4)
                .filter(|&b| definitions & (1 << b) != 0)
                .map(|b| blocks[b])
                .collect();
            for live_mask in [None, Some(0), Some(15), Some(5), Some(10)] {
                let live_in: Option<Vec<_>> = live_mask.map(|bits| {
                    (0..4)
                        .filter(|&b| bits & (1 << b) != 0)
                        .map(|b| blocks[b])
                        .collect()
                });
                let mut expected = HashSet::default();
                let mut pending: Vec<_> = (0..4).filter(|&b| definitions & (1 << b) != 0).collect();
                while let Some(block) = pending.pop() {
                    for &target in &frontiers[&block] {
                        if live_mask.is_some_and(|bits| bits & (1 << target) == 0) {
                            continue;
                        }
                        if expected.insert(target) {
                            pending.push(target);
                        }
                    }
                }
                let expected: Vec<_> = (0..4)
                    .filter(|b| expected.contains(b))
                    .map(|b| blocks[b])
                    .collect();
                assert_eq!(
                    info.iterated_dominance_frontier(&seeds, live_in.as_deref())
                        .unwrap(),
                    expected,
                    "mask {mask}, defs {definitions}, live {live_mask:?}"
                );
            }
        }
    }
}
