use llparse::hash::HashSet;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/post_dominance.ll");
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(module: &Module, f: FunctionId, name: &str) -> BlockId {
    *module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn diamonds_multiple_exits_and_control_dependence_frontiers_use_real_block_handles() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&module, "diamond");
    let [entry, left, right, join] =
        ["entry", "left", "right", "join"].map(|n| block(&module, f, n));
    let before = format!("{module:?}");
    let cfg = module.control_flow_graph(f).unwrap();
    let info = cfg.post_dominance_info().unwrap();
    assert_eq!(info.function(), f);
    assert_eq!(info.roots(), [join]);
    assert_eq!(info.virtual_exit_children(), [join]);
    for b in [entry, left, right] {
        assert_eq!(info.immediate_post_dominator(b), Ok(Some(join)));
    }
    assert_eq!(info.immediate_post_dominator(join), Ok(None));
    assert_eq!(
        info.nearest_common_post_dominator(left, right),
        Ok(Some(join))
    );
    assert_eq!(
        info.nearest_common_post_dominator(left, left),
        Ok(Some(left))
    );
    assert_eq!(info.post_dominance_frontier(left), Ok(vec![entry]));
    assert_eq!(info.post_dominance_frontier(right), Ok(vec![entry]));
    assert_eq!(info.post_dominance_frontier(join), Ok(vec![]));
    assert_eq!(info.post_dominates(left, entry), Ok(false));
    assert_eq!(info.post_dominates(join, entry), Ok(true));
    assert_eq!(info.strictly_post_dominates(join, join), Ok(false));
    assert_eq!(format!("{module:?}"), before);
    let f = function(&module, "two_exits");
    let [entry, left, right] = ["entry", "left", "right"].map(|n| block(&module, f, n));
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(info.roots(), [left, right]);
    assert_eq!(info.virtual_exit_children(), [entry, left, right]);
    assert_eq!(info.nearest_common_post_dominator(left, right), Ok(None));
    assert_eq!(info.immediate_post_dominator(entry), Ok(None));
    stable(&module);
}

#[test]
fn infinite_and_disconnected_regions_have_explicit_deterministic_roots() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&module, "infinite_arm");
    let [entry, a, b, exit] = ["entry", "a", "b", "exit"].map(|n| block(&module, f, n));
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(info.roots(), [exit, b]);
    assert_eq!(info.virtual_exit_children(), [entry, b, exit]);
    assert_eq!(info.immediate_post_dominator(a), Ok(Some(b)));
    assert_eq!(info.post_dominates(exit, entry), Ok(false));
    assert_eq!(info.post_dominates(b, a), Ok(true));
    assert_eq!(info.post_dominance_frontier(b), Ok(vec![entry, b]));
    let f = function(&module, "disconnected");
    let [entry, dead, exit, loop_] =
        ["entry", "dead", "dead_exit", "loop"].map(|n| block(&module, f, n));
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(info.roots(), [entry, exit, loop_]);
    assert_eq!(info.immediate_post_dominator(dead), Ok(Some(exit)));
    assert_eq!(info.immediate_post_dominator(loop_), Ok(None));
    assert_eq!(info.nearest_common_post_dominator(dead, entry), Ok(None));
}

// Independent finite-path oracle over the augmented graph. A selected root has
// an extra edge to the virtual exit. Node avoidance answers all-path dominance
// without computing a tree, a frontier or immediate/common dominators.
fn avoids(module: &Module, start: BlockId, avoid: BlockId, roots: &HashSet<BlockId>) -> bool {
    let mut seen = HashSet::from_iter([avoid]);
    let mut pending = vec![start];
    while let Some(b) = pending.pop() {
        if !seen.insert(b) {
            continue;
        }
        if roots.contains(&b) {
            return true;
        }
        pending.extend(module.successors(b).unwrap());
    }
    false
}
fn check_paths(module: &Module, f: FunctionId) {
    let info = module.post_dominance_info(f).unwrap();
    let roots: HashSet<_> = info.roots().iter().copied().collect();
    let blocks = module.function(f).unwrap().blocks();
    for &a in blocks {
        for &b in blocks {
            let expected = !avoids(module, b, a, &roots);
            assert_eq!(info.post_dominates(a, b), Ok(expected));
            assert_eq!(info.strictly_post_dominates(a, b), Ok(expected && a != b));
            let common: Vec<_> = blocks
                .iter()
                .copied()
                .filter(|&c| !avoids(module, a, c, &roots) && !avoids(module, b, c, &roots))
                .collect();
            let nearest = common
                .iter()
                .copied()
                .find(|&n| common.iter().all(|&c| !avoids(module, n, c, &roots)));
            assert_eq!(info.nearest_common_post_dominator(a, b), Ok(nearest));
        }
        let strict: Vec<_> = blocks
            .iter()
            .copied()
            .filter(|&b| b != a && !avoids(module, a, b, &roots))
            .collect();
        let immediate = strict
            .iter()
            .copied()
            .find(|&n| strict.iter().all(|&c| !avoids(module, n, c, &roots)));
        assert_eq!(info.immediate_post_dominator(a), Ok(immediate));
    }
}

#[test]
fn path_avoidance_oracle_checks_all_pairs_in_cycles_parallel_edges_and_unreachable_regions() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    for (f, _) in module.functions() {
        check_paths(&module, f);
    }
}

#[cfg(debug_assertions)]
#[test]
fn declarations_foreign_and_cross_function_handles_are_checked_without_mutation() {
    let module = llvm_parse::parse_module(format!("declare void @decl()\n{SOURCE}")).unwrap();
    let info = module
        .post_dominance_info(function(&module, "decl"))
        .unwrap();
    assert!(info.roots().is_empty());
    assert!(info.virtual_exit_children().is_empty());
    let f = function(&module, "diamond");
    let a = block(&module, f, "entry");
    let other = block(&module, function(&module, "two_exits"), "entry");
    let mut foreign = Module::new();
    let foreign_f = foreign.add_function("f");
    let foreign_b = foreign.append_block(foreign_f, None).unwrap();
    let before = format!("{module:?}");
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(
        info.immediate_post_dominator(other),
        Err(IrError::CrossFunction)
    );
    assert_eq!(info.post_dominates(a, other), Err(IrError::CrossFunction));
    assert_eq!(
        info.nearest_common_post_dominator(other, a),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.post_dominance_frontier(foreign_b),
        Err(IrError::ForeignHandle)
    );
    assert!(matches!(
        module.post_dominance_info(foreign_f),
        Err(IrError::ForeignHandle)
    ));
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn native_deep_exitless_graphs_are_iterative_and_can_be_reanalyzed_after_edits() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let blocks: Vec<_> = (0..12_000)
        .map(|_| module.append_block(f, None).unwrap())
        .collect();
    for (index, &b) in blocks.iter().enumerate() {
        let next = blocks
            .get(index + 1)
            .copied()
            .unwrap_or_else(|| blocks[index - 1]);
        let target = module.block(next).unwrap().value;
        module
            .append_instruction_with_operands(
                b,
                Opcode::Br,
                None,
                InstructionData::Plain,
                &[target],
            )
            .unwrap();
    }
    let last = *blocks.last().unwrap();
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(info.roots(), [last]);
    assert_eq!(info.post_dominates(last, blocks[0]), Ok(true));
    assert_eq!(
        info.immediate_post_dominator(blocks[0]),
        Ok(Some(blocks[1]))
    );
    drop(info);
    // Introduce an earlier real exit, disconnecting the old infinite region.
    // Reanalysis must change the roots and the old root's dominance relation.
    let middle = blocks[blocks.len() / 2];
    let terminator = module.block(middle).unwrap().instructions()[0];
    module.erase_instruction(terminator).unwrap();
    module
        .append_instruction_with_operands(middle, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert!(module.instruction(terminator).is_err());
    let info = module.post_dominance_info(f).unwrap();
    assert_eq!(info.roots(), [middle, last]);
    assert_eq!(info.post_dominates(last, blocks[0]), Ok(false));
    assert_eq!(info.post_dominates(middle, blocks[0]), Ok(true));
    assert_eq!(
        info.nearest_common_post_dominator(blocks[0], last),
        Ok(None)
    );
    module.verify().unwrap();
}
