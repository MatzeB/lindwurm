use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

#[test]
fn borrowed_cfg_preserves_edge_occurrences_and_supports_repeated_analysis_queries() {
    let module = llvm_parse::parse(include_str!("../fixtures/value_graph_redirect.ll")).unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [entry, old, new] = <[_; 3]>::try_from(f.blocks()).unwrap();
    let graph = module.control_flow_graph(function).unwrap();
    assert_eq!(graph.function(), function);
    assert_eq!(graph.entry(), Some(entry));
    assert_eq!(graph.blocks(), &[entry, old, new]);
    assert_eq!(graph.successors(entry).unwrap(), &[old, new, old, old]);
    assert_eq!(graph.predecessors(old).unwrap(), &[entry, entry, entry]);
    for &block in graph.blocks() {
        assert_eq!(
            graph.successors(block).unwrap(),
            module.successors(block).unwrap()
        );
        assert_eq!(
            graph.predecessors(block).unwrap(),
            module.predecessors(block).unwrap()
        );
    }
    let tree = graph.dominator_tree().unwrap();
    assert_eq!(tree.immediate_dominator(old), Some(entry));
    assert_eq!(tree.immediate_dominator(new), Some(entry));
    let without_one_parallel = graph.reachable_without_edge(entry, 0).unwrap();
    assert!(without_one_parallel.contains(&old));
    assert!(without_one_parallel.contains(&new));
    let without_unique = graph.reachable_without_edge(entry, 1).unwrap();
    assert!(without_unique.contains(&old));
    assert!(!without_unique.contains(&new));
    assert_eq!(
        graph.reachable_without_edge(entry, usize::MAX),
        Err(IrError::InvalidEdgeSelection)
    );
    assert_eq!(
        graph.reachable_without_edge(old, 0),
        Err(IrError::InvalidEdgeSelection)
    );
    module.verify().unwrap();
}

#[cfg(debug_assertions)]
#[test]
fn declarations_and_blocks_outside_the_view_have_explicit_query_results() {
    let module = llvm_parse::parse("declare void @declaration()\ndefine void @f() {\nentry:\n  ret void\n}\ndefine void @g() {\nentry:\n  ret void\n}\n").unwrap();
    let functions: Vec<_> = module
        .functions()
        .map(|(id, f)| (id, f.blocks().to_vec()))
        .collect();
    let declaration = module.control_flow_graph(functions[0].0).unwrap();
    assert!(declaration.blocks().is_empty());
    assert_eq!(declaration.entry(), None);
    assert!(declaration.dominator_tree().is_none());
    let graph = module.control_flow_graph(functions[1].0).unwrap();
    assert_eq!(
        graph.successors(functions[2].1[0]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        graph.predecessors(functions[2].1[0]),
        Err(IrError::CrossFunction)
    );
    let mut other = Module::new();
    let foreign_function = other.add_function("foreign");
    let foreign_block = other.append_block(foreign_function, None).unwrap();
    assert!(matches!(
        module.control_flow_graph(foreign_function),
        Err(IrError::ForeignHandle)
    ));
    assert_eq!(graph.successors(foreign_block), Err(IrError::ForeignHandle));
    assert_eq!(
        graph.predecessors(foreign_block),
        Err(IrError::ForeignHandle)
    );
}

#[test]
fn adjacency_can_be_queried_before_non_cfg_operands_are_initialized() {
    let mut module = Module::new();
    let function = module
        .add_function_with_type("staged", Type::Integer(32))
        .unwrap();
    let entry = module.append_block(function, Some("entry".into())).unwrap();
    let exit = module.append_block(function, Some("exit".into())).unwrap();
    let load = module
        .append_instruction(entry, Opcode::Load, Some((TypeRef::I32, None)), 1)
        .unwrap();
    let branch = module
        .append_instruction(entry, Opcode::Br, None, 1)
        .unwrap();
    let ret = module
        .append_instruction(exit, Opcode::Ret, None, 1)
        .unwrap();
    let target = module.block(exit).unwrap().value;
    module
        .set_operand(module.instruction(branch).unwrap().operands()[0], target)
        .unwrap();
    {
        let graph = module.control_flow_graph(function).unwrap();
        assert_eq!(graph.successors(entry).unwrap(), &[exit]);
        assert_eq!(graph.predecessors(exit).unwrap(), &[entry]);
        assert_eq!(
            graph.dominator_tree().unwrap().immediate_dominator(exit),
            Some(entry)
        );
    }
    let address = module
        .add_constant_value(
            Type::Pointer { address_space: 0 },
            llparse::llvm_ir::Constant::Null,
        )
        .unwrap();
    module
        .set_operand(module.instruction(load).unwrap().operands()[0], address)
        .unwrap();
    module
        .set_operand(
            module.instruction(ret).unwrap().operands()[0],
            module.instruction(load).unwrap().result.unwrap(),
        )
        .unwrap();
    module.verify().unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert!(llvm_parse::parse(&text).is_ok());
}
