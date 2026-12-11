// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{BlockId, FunctionId, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print, llvm_transform};
fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn function(module: &Module) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("f"))
        .unwrap()
        .0
}

#[test]
fn natural_loop_views_share_cfg_dominance_and_canonical_form_queries() {
    let module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_groups.ll")).unwrap();
    let f = function(&module);
    let (header, left, right, skip, exit) = (
        block(&module, "header"),
        block(&module, "left"),
        block(&module, "right"),
        block(&module, "skip"),
        block(&module, "exit"),
    );
    let info = module.loop_info(f).unwrap();
    assert_eq!(info.function(), f);
    assert_eq!(info.loops().len(), 1);
    let loop_ = info.loop_for_header(header).unwrap().unwrap();
    assert_eq!(loop_.blocks(), [header, left, right]);
    assert_eq!(loop_.backedge_sources(), [left, right]);
    assert_eq!(loop_.exit_blocks(), [exit]);
    assert_eq!(loop_.parent(), None);
    assert_eq!(loop_.depth(), 1);
    assert_eq!(loop_.predecessor(), None);
    assert_eq!(loop_.preheader(), None);
    assert_eq!(loop_.latch(), None);
    assert!(!loop_.has_dedicated_exits());
    assert!(loop_.contains(left));
    assert!(!loop_.contains(skip));
    assert_eq!(info.innermost_loop(left).unwrap().unwrap().header(), header);
    assert!(info.innermost_loop(skip).unwrap().is_none());
    assert_eq!(
        info.control_flow_graph().successors(left).unwrap(),
        [header, exit]
    );
    let value = module
        .instruction(module.block(header).unwrap().instructions()[1])
        .unwrap()
        .result
        .unwrap();
    assert!(
        info.dominance_info()
            .value_available_on_edge(value, left, 0)
            .unwrap()
    );
}

#[test]
fn parallel_edge_occurrences_are_not_unique_preheaders_or_latches() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_parallel_edges.ll"))
            .unwrap();
    let f = function(&module);
    let (entry, header, latch) = (
        block(&module, "entry"),
        block(&module, "header"),
        block(&module, "latch"),
    );
    {
        let info = module.loop_info(f).unwrap();
        let loop_ = info.loop_for_header(header).unwrap().unwrap();
        assert_eq!(loop_.outside_predecessors(), [entry, entry]);
        assert_eq!(loop_.predecessor(), Some(entry));
        assert_eq!(loop_.preheader(), None);
        assert_eq!(loop_.backedge_sources(), [latch, latch]);
        assert_eq!(loop_.latch(), None);
        assert!(loop_.has_dedicated_exits());
    }
    let added = llvm_transform::simplify_loop(&mut module, header)
        .unwrap()
        .unwrap();
    let info = module.loop_info(f).unwrap();
    let loop_ = info.loop_for_header(header).unwrap().unwrap();
    assert_eq!(loop_.preheader(), Some(added[0]));
    assert_eq!(loop_.latch(), Some(added[1]));
}

#[test]
fn nesting_and_innermost_membership_are_independent_of_block_layout() {
    let source = "define void @f(i1 %c) {\nentry:\n br label %outer\nouter:\n br label %inner\ninner:\n br i1 %c, label %inner, label %after_inner\nafter_inner:\n br i1 %c, label %outer, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = function(&module);
    let order = module.function(f).unwrap().blocks().to_vec();
    for reorder in [false, true] {
        if reorder {
            module
                .set_block_order(f, &[order[0], order[2], order[3], order[1], order[4]])
                .unwrap();
        }
        let info = module.loop_info(f).unwrap();
        let outer = info.loop_for_header(order[1]).unwrap().unwrap();
        let inner = info.loop_for_header(order[2]).unwrap().unwrap();
        assert_eq!(info.loops().len(), 2);
        assert_eq!(outer.depth(), 1);
        assert_eq!(outer.parent(), None);
        assert_eq!(inner.depth(), 2);
        assert_eq!(inner.parent(), Some(order[1]));
        assert!(outer.contains(order[2]));
        assert!(!inner.contains(order[1]));
        assert_eq!(
            info.innermost_loop(order[2]).unwrap().unwrap().header(),
            order[2]
        );
        assert_eq!(
            info.innermost_loop(order[3]).unwrap().unwrap().header(),
            order[1]
        );
        assert_eq!(inner.preheader(), Some(order[1]));
        assert_eq!(outer.latch(), Some(order[3]));
    }
}

#[test]
fn a_natural_self_loop_inside_an_irreducible_cycle_is_still_found_and_prepared() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_info_irreducible_subloop.ll"))
            .unwrap();
    let f = function(&module);
    let (a, b) = (block(&module, "a"), block(&module, "b"));
    {
        let info = module.loop_info(f).unwrap();
        assert_eq!(info.loops().len(), 1);
        let loop_ = info.loop_for_header(a).unwrap().unwrap();
        assert_eq!(loop_.blocks(), [a]);
        assert_eq!(loop_.latch(), Some(a));
        assert_eq!(loop_.exit_blocks(), [b]);
        assert!(info.innermost_loop(b).unwrap().is_none());
    }
    assert_eq!(
        llvm_transform::simplify_loop(&mut module, a)
            .unwrap()
            .unwrap()
            .len(),
        2
    );
    assert_eq!(
        llvm_transform::simplify_loop(&mut module, a).unwrap(),
        Some(vec![])
    );
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn ordinary_unfilled_operands_are_allowed_and_dead_cycles_are_omitted() {
    let mut module = Module::new();
    let f = module.add_function_with_type("f", Type::Void).unwrap();
    let entry = module.append_block(f, None).unwrap();
    let header = module.append_block(f, None).unwrap();
    let dead = module.append_block(f, None).unwrap();
    let load = module
        .append_instruction(header, Opcode::Load, Some((TypeRef::I32, None)), 1)
        .unwrap();
    for (source, target) in [(entry, header), (header, header), (dead, dead)] {
        let branch = module
            .append_instruction(source, Opcode::Br, None, 1)
            .unwrap();
        module
            .set_operand(
                module.instruction(branch).unwrap().operands()[0],
                module.block(target).unwrap().value,
            )
            .unwrap();
    }
    assert!(
        module
            .operand(module.instruction(load).unwrap().operands()[0])
            .unwrap()
            .value
            .is_none()
    );
    let info = module.loop_info(f).unwrap();
    assert_eq!(info.loops().len(), 1);
    assert_eq!(info.loops()[0].header(), header);
    assert!(info.innermost_loop(dead).unwrap().is_none());
}

#[cfg(debug_assertions)]
#[test]
fn empty_functions_and_scope_errors_have_explicit_results() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_groups.ll")).unwrap();
    let other = module.add_function("other");
    let other_block = module.append_block(other, None).unwrap();
    let empty = module.add_function("empty");
    let foreign =
        llvm_parse::parse_module(include_str!("../fixtures/loop_simplify_groups.ll")).unwrap();
    let info = module.loop_info(function(&module)).unwrap();
    assert_eq!(
        info.loop_for_header(other_block).unwrap_err(),
        IrError::CrossFunction
    );
    assert_eq!(
        info.innermost_loop(block(&foreign, "header")).unwrap_err(),
        IrError::ForeignHandle
    );
    assert_eq!(
        module.loop_info(function(&foreign)).unwrap_err(),
        IrError::ForeignHandle
    );
    assert!(module.loop_info(empty).unwrap().loops().is_empty());
    let invalid =
        llvm_parse::parse_module_unverified("define void @f() {\nentry:\n br label %entry\n}\n")
            .unwrap();
    assert_eq!(
        invalid.loop_info(function(&invalid)).unwrap_err(),
        IrError::InvalidEntryBlock
    );
}
