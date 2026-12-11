use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn nodes(module: &Module, node: MetadataId) -> Vec<MetadataId> {
    module
        .metadata_node(node)
        .unwrap()
        .data
        .as_ref()
        .unwrap()
        .values()
        .filter_map(|v| match v {
            MetadataValue::Node(id) => Some(*id),
            _ => None,
        })
        .collect()
}
fn inputs(module: &Module, node: MetadataId) -> Vec<ValueId> {
    module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .map(|slot| module.operand(slot).unwrap().value.unwrap())
        .collect()
}
fn function(module: &mut Module, name: &str) -> (FunctionId, ValueId, ValueId) {
    let f = module.add_function(name);
    let x = module.add_argument(f, Type::Integer(32), None).unwrap();
    let y = module.add_argument(f, Type::Integer(32), None).unwrap();
    let b = module.append_block(f, None).unwrap();
    module
        .append_instruction_with_operands(b, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    (f, x, y)
}

#[test]
fn affected_cycles_and_shared_paths_are_copied_without_mutating_source_publications() {
    let mut module = llvm_parse::parse_module("!source = !{!0, !1, !2}\n!0 = distinct !{!0, !1}\n!1 = !{!0, !2, i32 1, i32 7}\n!2 = !{!\"unchanged\"}\n").unwrap();
    let roots: Vec<_> = (0..3).map(|n| module.metadata_reference(n)).collect();
    let old_data: Vec<_> = roots
        .iter()
        .map(|&n| module.metadata_node(n).unwrap().clone())
        .collect();
    let old = inputs(&module, roots[1]);
    let old_uses = module.value(old[0]).unwrap().uses().to_vec();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let mapped = module
        .clone_metadata_with_values(
            &[roots[0], roots[1], roots[2], roots[0]],
            &[(old[0], two), (old[0], two)],
        )
        .unwrap();
    assert_ne!(mapped[0], roots[0]);
    assert_ne!(mapped[1], roots[1]);
    assert_eq!(mapped[2], roots[2]);
    assert_eq!(mapped[3], mapped[0]);
    assert_eq!(nodes(&module, mapped[0]), vec![mapped[0], mapped[1]]);
    assert_eq!(nodes(&module, mapped[1]), vec![mapped[0], roots[2]]);
    assert_eq!(inputs(&module, mapped[1]), vec![two, old[1]]);
    assert!(module.metadata_node(mapped[0]).unwrap().distinct);
    assert!(!module.metadata_node(mapped[1]).unwrap().distinct);
    assert!(module.metadata_node(mapped[0]).unwrap().number.is_none());
    for (&id, data) in roots.iter().zip(&old_data) {
        assert_eq!(module.metadata_node(id).unwrap(), data);
    }
    assert_eq!(module.value(old[0]).unwrap().uses(), old_uses);
    module.add_named_metadata("copy".into(), mapped).unwrap();
    stable(&module);
}

#[test]
fn specialized_fields_preserve_scalar_properties_and_remap_sparse_value_slots() {
    let mut module = llvm_parse::parse_module("!source = !{!0, !1}\n!0 = !DISubrange(lowerBound: -2, count: i32 4, stride: 4)\n!1 = !{!0, !0}\n").unwrap();
    let a = module.metadata_reference(0);
    let b = module.metadata_reference(1);
    let old = inputs(&module, a)[0];
    let eight = module.add_integer_constant(Type::Integer(32), 8).unwrap();
    let new = module
        .clone_metadata_with_values(&[b, a], &[(old, eight)])
        .unwrap();
    assert_eq!(nodes(&module, new[0]), vec![new[1], new[1]]);
    assert_eq!(inputs(&module, new[1]), vec![eight]);
    let original = module.metadata_node(a).unwrap().data.as_ref().unwrap();
    let cloned = module.metadata_node(new[1]).unwrap().data.as_ref().unwrap();
    for field in [DebugField::LowerBound, DebugField::Stride] {
        assert_eq!(cloned.debug_field(field), original.debug_field(field));
    }
    module.add_named_metadata("copy".into(), new).unwrap();
    stable(&module);
}

#[test]
fn native_debug_argument_lists_can_move_functions_with_a_complete_value_map() {
    let mut module = Module::new();
    let (f, x, y) = function(&mut module, "f");
    let (g, a, b) = function(&mut module, "g");
    let source = module.add_debug_argument_list(&[x, y, x]).unwrap();
    let wrapper = module
        .add_metadata_as_value(Some(f), MetadataAsValueData::Node(source))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_metadata_with_values(&[source], &[(x, a)]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(format!("{module:?}"), before);
    let mapped = module
        .clone_metadata_with_values(&[source, source], &[(x, a), (y, b)])
        .unwrap();
    assert_eq!(mapped[0], mapped[1]);
    assert_ne!(mapped[0], source);
    assert_eq!(
        module.debug_argument_list(mapped[0]).unwrap(),
        Some(vec![a, b, a])
    );
    assert_eq!(
        module.debug_argument_list(source).unwrap(),
        Some(vec![x, y, x])
    );
    assert_eq!(
        module.metadata_as_value(wrapper).unwrap().data(),
        &MetadataAsValueData::Node(source)
    );
    module
        .add_metadata_as_value(Some(g), MetadataAsValueData::Node(mapped[0]))
        .unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn unused_and_identity_maps_are_noops_while_conflicts_foreign_and_pending_links_error() {
    let mut module =
        llvm_parse::parse_module("!root = !{!0}\n!0 = distinct !{!0, i32 1}\n").unwrap();
    let root = module.metadata_reference(0);
    let one = inputs(&module, root)[0];
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let wide = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let mut foreign = Module::new();
    let foreign_root = foreign.reserve_inline_metadata(false);
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_metadata_with_values(&[root], &[]).unwrap(),
        vec![root]
    );
    assert_eq!(
        module
            .clone_metadata_with_values(&[root], &[(one, one), (two, three)])
            .unwrap(),
        vec![root]
    );
    assert_eq!(
        module
            .clone_metadata_with_values(&[], &[(one, two)])
            .unwrap(),
        vec![]
    );
    assert_eq!(
        module.clone_metadata_with_values(&[root], &[(one, two), (one, three)]),
        Err(IrError::ConflictingValueMapping)
    );
    assert_eq!(
        module.clone_metadata_with_values(&[], &[(one, wide)]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(
        module.clone_metadata_with_values(&[root], &[(one, foreign_value)]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.clone_metadata_with_values(&[foreign_root], &[]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    let pending = module.reserve_inline_metadata(false);
    let parent = module
        .add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::Node(pending)],
            },
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_metadata_with_values(&[parent], &[]),
        Err(IrError::BrokenLink)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn value_maps_apply_once_and_ordinary_nodes_cannot_gain_local_inputs() {
    let mut module =
        llvm_parse::parse_module("!root = !{!0}\n!0 = !{i32 1, i32 2, i32 3}\n").unwrap();
    let root = module.metadata_reference(0);
    let original = inputs(&module, root);
    let mapped = module
        .clone_metadata_with_values(
            &[root],
            &[
                (original[0], original[1]),
                (original[1], original[2]),
                (original[2], original[0]),
            ],
        )
        .unwrap()[0];
    assert_eq!(
        inputs(&module, mapped),
        vec![original[1], original[2], original[0]]
    );
    let (_, local, _) = function(&mut module, "f");
    let before = format!("{module:?}");
    assert_eq!(
        module.clone_metadata_with_values(&[root], &[(original[0], local)]),
        Err(IrError::InvalidMetadata)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn exhaustive_four_node_graphs_match_an_independent_path_reachability_oracle() {
    let mut cases = 0;
    for encoding in 0..256usize {
        let mut code = encoding;
        let edges: Vec<_> = (0..4)
            .map(|_| {
                let edge = code % 4;
                code /= 4;
                edge
            })
            .collect();
        for seeds in 0..16usize {
            let mut module = Module::new();
            let old = module.add_integer_constant(Type::Integer(32), 1).unwrap();
            let new = module.add_integer_constant(Type::Integer(32), 2).unwrap();
            let roots: Vec<_> = (0..4)
                .map(|i| module.reserve_inline_metadata(i % 2 == 0))
                .collect();
            for (i, &root) in roots.iter().enumerate() {
                let mut fields = vec![MetadataValue::Node(roots[edges[i]])];
                let mut assignments = vec![];
                if seeds & (1 << i) != 0 {
                    let operand = module.add_metadata_value_operand(root, 1).unwrap();
                    fields.push(MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand,
                    });
                    assignments.push((operand, old));
                }
                module
                    .rewrite_metadata_data(
                        root,
                        i % 2 == 0,
                        MetadataNodeData::Tuple { operands: fields },
                        &assignments,
                    )
                    .unwrap();
            }
            let copies = module
                .clone_metadata_with_values(&roots, &[(old, new)])
                .unwrap();
            for i in 0..4 {
                let mut visited = [false; 4];
                let mut cursor = i;
                let mut expected = false;
                while !visited[cursor] {
                    visited[cursor] = true;
                    expected |= seeds & (1 << cursor) != 0;
                    cursor = edges[cursor];
                }
                assert_eq!(
                    copies[i] != roots[i],
                    expected,
                    "edges={edges:?}, seeds={seeds}, node={i}"
                );
                assert_eq!(nodes(&module, copies[i]), vec![copies[edges[i]]]);
                assert_eq!(
                    module.metadata_node(copies[i]).unwrap().distinct,
                    i % 2 == 0
                );
                if seeds & (1 << i) != 0 {
                    assert_eq!(inputs(&module, copies[i]), vec![new]);
                }
            }
            module.verify().unwrap();
            cases += 1;
        }
    }
    assert_eq!(cases, 4096);
}

#[test]
fn deep_metadata_paths_are_cloned_without_recursive_graph_walks() {
    let mut module = Module::new();
    let depth = 4096;
    let old = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let new = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let source: Vec<_> = (0..depth)
        .map(|_| module.reserve_inline_metadata(false))
        .collect();
    for (index, &node) in source.iter().enumerate() {
        let (field, assignments) = if index + 1 < depth {
            (MetadataValue::Node(source[index + 1]), vec![])
        } else {
            let operand = module.add_metadata_value_operand(node, 0).unwrap();
            (
                MetadataValue::TypedValue {
                    ty: TypeRef::I32,
                    operand,
                },
                vec![(operand, old)],
            )
        };
        module
            .rewrite_metadata_data(
                node,
                false,
                MetadataNodeData::Tuple {
                    operands: vec![field],
                },
                &assignments,
            )
            .unwrap();
    }
    module
        .add_named_metadata("deep".into(), vec![source[0]])
        .unwrap();
    let (f, x, _) = function(&mut module, "f");
    let (g, y, _) = function(&mut module, "g");
    let args = module.add_debug_argument_list(&[x]).unwrap();
    module
        .add_metadata_as_value(Some(f), MetadataAsValueData::Node(args))
        .unwrap();
    let copies = module
        .clone_metadata_with_values(&[source[0], args], &[(old, new), (x, y)])
        .unwrap();
    module
        .add_named_metadata("deep_copy".into(), vec![copies[0]])
        .unwrap();
    module
        .add_metadata_as_value(Some(g), MetadataAsValueData::Node(copies[1]))
        .unwrap();
    let mut current = copies[0];
    for (index, &original) in source.iter().enumerate() {
        assert_ne!(current, original);
        if index + 1 == depth {
            assert_eq!(inputs(&module, current), vec![new]);
        } else {
            current = nodes(&module, current)[0];
        }
    }
    module.verify().unwrap();
}
