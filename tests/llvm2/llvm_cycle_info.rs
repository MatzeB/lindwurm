// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::hash::{HashMap, HashSet};
use llparse::llvm_ir::{BlockId, IrError, Module};
use llparse::{llvm_parse, llvm_print};

fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .copied()
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn analyze(source: &str) -> Module {
    let module = llvm_parse::parse_module(source).unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    module
}

#[test]
fn nested_reducible_cycles_expose_layout_order_nesting_and_shared_cfg() {
    let module = analyze(
        r#"define void @f(i1 %c) {
entry:
 br label %outer
outer:
 br label %inner
inner:
 br i1 %c, label %body, label %latch
body:
 br label %inner
latch:
 br i1 %c, label %outer, label %exit
exit:
 ret void
}
"#,
    );
    let outer = block(&module, "outer");
    let inner = block(&module, "inner");
    let body = block(&module, "body");
    let latch = block(&module, "latch");
    let f = module.block(outer).unwrap().parent;
    let info = module.cycle_info(f).unwrap();
    assert_eq!(info.function(), f);
    assert_eq!(info.roots(), [outer]);
    assert_eq!(info.cycles().len(), 2);
    let a = info.cycle_for_header(outer).unwrap().unwrap();
    let b = info.cycle_for_header(inner).unwrap().unwrap();
    assert_eq!(a.blocks(), [outer, inner, body, latch]);
    assert_eq!(b.blocks(), [inner, body]);
    assert_eq!(a.children(), [inner]);
    assert!(b.children().is_empty());
    assert_eq!(a.parent(), None);
    assert_eq!(b.parent(), Some(outer));
    assert_eq!((a.depth(), b.depth()), (1, 2));
    assert_eq!(a.entries(), [outer]);
    assert_eq!(b.entries(), [inner]);
    assert!(a.is_reducible() && b.is_reducible());
    assert!(a.contains(body));
    assert!(!b.contains(latch));
    assert_eq!(info.innermost_cycle(body).unwrap().unwrap().header(), inner);
    assert_eq!(
        info.innermost_cycle(latch).unwrap().unwrap().header(),
        outer
    );
    assert!(
        info.innermost_cycle(block(&module, "exit"))
            .unwrap()
            .is_none()
    );
    assert_eq!(info.control_flow_graph().successors(body).unwrap(), [inner]);
    let natural = module.loop_info(f).unwrap();
    for cycle in info.cycles() {
        let loop_ = natural.loop_for_header(cycle.header()).unwrap().unwrap();
        assert_eq!(cycle.blocks(), loop_.blocks());
        assert_eq!(cycle.parent(), loop_.parent());
    }
}

#[test]
fn irreducible_cycles_follow_reverse_successor_dfs_and_have_multiple_entries() {
    let source = r#"define void @f(i1 %c, i32 %which) {
entry:
 br i1 %c, label %a, label %b
a:
 br label %join
b:
 br label %join
join:
 switch i32 %which, label %exit [i32 0, label %a i32 1, label %b]
exit:
 ret void
}
"#;
    for swapped in [false, true] {
        let source = if swapped {
            source.replace("label %a, label %b", "label %b, label %a")
        } else {
            source.into()
        };
        let module = analyze(&source);
        let a = block(&module, "a");
        let b = block(&module, "b");
        let join = block(&module, "join");
        let info = module.cycle_info(module.block(a).unwrap().parent).unwrap();
        let (header, other) = if swapped { (a, b) } else { (b, a) };
        assert_eq!(info.roots(), [header]);
        let outer = info.cycle_for_header(header).unwrap().unwrap();
        assert_eq!(outer.blocks(), [a, b, join]);
        assert_eq!(outer.entries(), [header, other]);
        assert!(!outer.is_reducible());
        let nested = info.innermost_cycle(other).unwrap().unwrap();
        assert_eq!(nested.header(), join);
        assert_eq!(nested.parent(), Some(header));
        assert!(!nested.is_reducible());
        assert_eq!(nested.entries(), [join, other]);
        assert_eq!(info.cycles().len(), 2);
        assert!(
            module
                .loop_info(info.function())
                .unwrap()
                .loops()
                .is_empty()
        );
    }
}

#[test]
fn parallel_edges_dead_cycles_and_dead_entry_predecessors_are_distinguished() {
    let module = analyze(
        r#"define void @f(i1 %c) {
entry:
 br label %a
a:
 br label %b
b:
 br i1 %c, label %a, label %a
dead:
 br i1 %c, label %dead, label %b
}
"#,
    );
    let a = block(&module, "a");
    let b = block(&module, "b");
    let dead = block(&module, "dead");
    let info = module.cycle_info(module.block(a).unwrap().parent).unwrap();
    assert_eq!(info.cycles().len(), 1);
    let cycle = info.cycle_for_header(a).unwrap().unwrap();
    assert_eq!(cycle.blocks(), [a, b]);
    assert_eq!(cycle.entries(), [a, b]);
    assert!(!cycle.is_reducible()); // LLVM counts the dead outside edge.
    assert!(info.innermost_cycle(dead).unwrap().is_none());
    assert!(info.cycle_for_header(dead).unwrap().is_none());
    let without_dead_edge = llvm_print::print_module(&module)
        .unwrap()
        .replace("label %dead, label %b", "label %dead, label %dead");
    let module = analyze(&without_dead_edge);
    let info = module
        .cycle_info(module.functions().next().unwrap().0)
        .unwrap();
    assert_eq!(info.cycles().len(), 1);
    assert!(info.cycles()[0].is_reducible());
}

#[cfg(debug_assertions)]
#[test]
fn empty_forests_and_foreign_function_queries_are_checked() {
    let module = analyze(
        "declare void @decl()\ndefine void @f() {\nentry:\n ret void\n}\ndefine void @g() {\nother:\n ret void\n}\n",
    );
    for (f, _) in module.functions() {
        let info = module.cycle_info(f).unwrap();
        assert!(info.cycles().is_empty());
        assert!(info.roots().is_empty());
    }
    let entry = block(&module, "entry");
    let info = module
        .cycle_info(module.block(entry).unwrap().parent)
        .unwrap();
    assert!(info.innermost_cycle(entry).unwrap().is_none());
    assert!(matches!(
        info.cycle_for_header(block(&module, "other")),
        Err(IrError::CrossFunction)
    ));
    let invalid =
        llvm_parse::parse_module_unverified("define void @f() {\nentry:\n br label %entry\n}\n")
            .unwrap();
    assert!(matches!(
        invalid.cycle_info(invalid.functions().next().unwrap().0),
        Err(IrError::InvalidEntryBlock)
    ));
    let other = analyze("define void @f() {\nforeign:\n ret void\n}\n");
    assert!(matches!(
        info.innermost_cycle(block(&other, "foreign")),
        Err(IrError::ForeignHandle)
    ));
    assert!(matches!(
        module.cycle_info(other.functions().next().unwrap().0),
        Err(IrError::ForeignHandle)
    ));
}

// Independent SCC oracle: compute reachability by transitive closure, split
// maximal cyclic SCCs, then recursively remove their first DFS-discovered node.
// No bottom-up DFS-backedge expansion or existing cycle/loop algorithm is used.
fn oracle(
    nodes: &[BlockId],
    edges: &HashMap<BlockId, Vec<BlockId>>,
    rank: &HashMap<BlockId, usize>,
    result: &mut HashSet<Vec<usize>>,
) {
    let n = nodes.len();
    let mut reach = vec![vec![false; n]; n];
    for (i, b) in nodes.iter().enumerate() {
        for target in &edges[b] {
            if let Some(j) = nodes.iter().position(|b| b == target) {
                reach[i][j] = true;
            }
        }
    }
    for k in 0..n {
        for i in 0..n {
            for j in 0..n {
                reach[i][j] |= reach[i][k] && reach[k][j];
            }
        }
    }
    let mut seen = HashSet::default();
    for (i, row) in reach.iter().enumerate() {
        if !row[i] || !seen.insert(i) {
            continue;
        }
        let mut group: Vec<_> = (0..n).filter(|&j| row[j] && reach[j][i]).collect();
        seen.extend(group.iter().copied());
        let mut key: Vec<_> = group.iter().map(|&j| rank[&nodes[j]]).collect();
        key.sort_unstable();
        result.insert(key);
        group.sort_by_key(|&j| rank[&nodes[j]]);
        let children: Vec<_> = group.into_iter().skip(1).map(|j| nodes[j]).collect();
        oracle(&children, edges, rank, result);
    }
}

#[test]
fn generated_cycle_forests_match_an_independent_scc_decomposition() {
    let cases = (0..512u64)
        .map(|mask| (3, mask))
        .chain((0..128u64).map(|seed| (6, seed.wrapping_add(1).wrapping_mul(0x9e3779b97f4a7c15))));
    for (size, mask) in cases {
        let mut source =
            String::from("define void @f(i32 %which) {\nentry:\n switch i32 %which, label %n0 [");
        for i in 1..size {
            source.push_str(&format!("i32 {i}, label %n{i} "));
        }
        source.push_str("]\n");
        for i in 0..size {
            source.push_str(&format!("n{i}:\n switch i32 %which, label %exit ["));
            for j in 0..size {
                if mask & (1 << (i * size + j)) != 0 {
                    source.push_str(&format!("i32 {j}, label %n{j} "));
                }
            }
            source.push_str("]\n");
        }
        source.push_str("exit:\n ret void\n}\n");
        let module = llvm_parse::parse_module(&source).unwrap();
        let info = module
            .cycle_info(module.functions().next().unwrap().0)
            .unwrap();
        let cfg = info.control_flow_graph();
        let edges: HashMap<_, _> = cfg
            .blocks()
            .iter()
            .map(|&b| (b, cfg.successors(b).unwrap().to_vec()))
            .collect();
        let (pre, _) = llparse::graph::dfs::pre_and_postorder(cfg.entry(), |b| {
            edges[&b].iter().rev().copied()
        });
        let rank: HashMap<_, _> = pre.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        let mut expected = HashSet::default();
        oracle(&pre, &edges, &rank, &mut expected);
        let actual: HashSet<_> = info
            .cycles()
            .iter()
            .map(|c| {
                let mut members: Vec<_> = c.blocks().iter().map(|b| rank[b]).collect();
                members.sort_unstable();
                members
            })
            .collect();
        assert_eq!(actual, expected, "mask={mask}");
        for cycle in info.cycles() {
            let expected_entries: HashSet<_> = cycle
                .blocks()
                .iter()
                .copied()
                .filter(|&b| {
                    b == cycle.header()
                        || cfg
                            .predecessors(b)
                            .unwrap()
                            .iter()
                            .any(|&p| !cycle.contains(p))
                })
                .collect();
            assert_eq!(
                cycle.entries().iter().copied().collect::<HashSet<_>>(),
                expected_entries
            );
            if let Some(parent) = cycle.parent() {
                let parent = info.cycle_for_header(parent).unwrap().unwrap();
                assert!(cycle.blocks().iter().all(|&b| parent.contains(b)));
                assert_eq!(cycle.depth(), parent.depth() + 1);
                assert!(parent.children().contains(&cycle.header()));
            }
            for &b in cycle.blocks() {
                let mut inner = info.innermost_cycle(b).unwrap().unwrap();
                assert!(inner.contains(b));
                while inner.header() != cycle.header() {
                    inner = info
                        .cycle_for_header(inner.parent().unwrap())
                        .unwrap()
                        .unwrap();
                }
            }
        }
    }
}

#[test]
fn deeply_nested_cycle_forests_are_built_without_recursive_traversal() {
    let size = 256;
    let mut source = String::from("define void @f(i1 %c) {\nentry:\n br label %n0\n");
    for i in 0..size {
        let previous = if i == 0 { 0 } else { i - 1 };
        let next = (i + 1).min(size - 1);
        source.push_str(&format!(
            "n{i}:\n br i1 %c, label %n{next}, label %n{previous}\n"
        ));
    }
    source.push_str("}\n");
    let module = llvm_parse::parse_module(&source).unwrap();
    let info = module
        .cycle_info(module.functions().next().unwrap().0)
        .unwrap();
    assert_eq!(info.cycles().len(), size);
    for i in 0..size {
        let cycle = info
            .cycle_for_header(block(&module, &format!("n{i}")))
            .unwrap()
            .unwrap();
        assert_eq!(cycle.depth(), i + 1);
        assert_eq!(cycle.blocks().len(), size - i);
        assert!(cycle.is_reducible());
    }
}

#[test]
fn rebuilding_after_cfg_edits_reflects_new_cycles_without_changing_block_handles() {
    let mut module = analyze(
        "define void @f(i1 %c) {\nentry:\n br label %loop\nloop:\n br i1 %c, label %loop, label %exit\nexit:\n ret void\n}\n",
    );
    let header = block(&module, "loop");
    let exit = block(&module, "exit");
    let f = module.block(header).unwrap().parent;
    let blocks = module.function(f).unwrap().blocks().to_vec();
    {
        let info = module.cycle_info(f).unwrap();
        assert_eq!(info.roots(), [header]);
        assert_eq!(info.cycles()[0].blocks(), [header]);
    }
    module.redirect_successor(header, 0, exit, &[]).unwrap();
    module.verify().unwrap();
    assert_eq!(module.function(f).unwrap().blocks(), blocks);
    let info = module.cycle_info(f).unwrap();
    assert!(info.cycles().is_empty());
    assert!(info.innermost_cycle(header).unwrap().is_none());
    let text = llvm_print::print_module(&module).unwrap();
    analyze(&text);
}
