use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}

fn value(copy: &RegionClone, old: ValueId) -> ValueId {
    copy.values
        .iter()
        .find(|&&(from, _)| from == old)
        .unwrap()
        .1
}

fn stable(m: &Module) {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    reparsed.verify().unwrap();
    assert_eq!(llvm_print::print_module(&reparsed).unwrap(), text);
}

#[test]
fn whole_loop_maps_cross_block_phis_and_ssa_in_requested_layout_order() {
    let mut m = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry: br label %header\nheader:\n %i = phi i32 [%x, %entry], [%next, %latch]\n %c = icmp ult i32 %i, 10\n br i1 %c, label %latch, label %exit\nlatch:\n %next = add i32 %i, 1\n br label %header\nexit: ret i32 %i\n}\n").unwrap();
    let f = function(&m, "f");
    let source = m.function(f).unwrap().blocks().to_vec();
    let x = m.function(f).unwrap().arguments()[0];
    let g = m.add_function_with_type("g", Type::Integer(32)).unwrap();
    let arg = m
        .add_argument(g, Type::Integer(32), Some("arg".into()))
        .unwrap();
    // Layout is independent of dominance and need not match source layout.
    let requested = [source[0], source[2], source[1], source[3]];
    let selection: Vec<_> = requested
        .iter()
        .enumerate()
        .map(|(i, &block)| (block, Some(format!("copy{i}").into())))
        .collect();
    let copy = m.clone_blocks_to_end(&selection, g, &[(x, arg)]).unwrap();
    assert_eq!(
        copy.blocks.iter().map(|&(old, _)| old).collect::<Vec<_>>(),
        requested
    );
    assert_eq!(
        copy.blocks.iter().map(|&(_, new)| new).collect::<Vec<_>>(),
        m.function(g).unwrap().blocks()
    );
    for (index, &(old, new)) in copy.blocks.iter().enumerate() {
        assert_eq!(
            copy.values[index],
            (m.block(old).unwrap().value, m.block(new).unwrap().value)
        );
        assert_eq!(
            m.name_str(m.block(new).unwrap().value).unwrap(),
            Some(format!("copy{index}").as_str())
        );
        let expected: Vec<_> = m
            .successors(old)
            .unwrap()
            .iter()
            .map(|target| {
                copy.blocks
                    .iter()
                    .find(|&&(from, _)| from == *target)
                    .unwrap()
                    .1
            })
            .collect();
        assert_eq!(m.successors(new).unwrap(), expected);
    }
    for &(old, new) in &copy.instructions {
        let original = m.instruction(old).unwrap();
        let cloned = m.instruction(new).unwrap();
        assert_eq!(original.opcode, cloned.opcode);
        assert_eq!(original.data(), cloned.data());
        for (&old_slot, &new_slot) in original.operands().iter().zip(cloned.operands()) {
            let input = m.operand(old_slot).unwrap().value.unwrap();
            let expected = if input == x {
                arg
            } else {
                copy.values
                    .iter()
                    .find(|&&(from, _)| from == input)
                    .map(|&(_, to)| to)
                    .unwrap_or(input)
            };
            assert_eq!(m.operand(new_slot).unwrap().value, Some(expected));
        }
        if let Some(result) = original.result {
            assert_eq!(cloned.result, Some(value(&copy, result)));
        }
    }
    assert_eq!(m.function(f).unwrap().blocks(), source);
    stable(&m);
}

#[test]
fn cross_block_forward_debug_uses_and_lists_share_one_complete_value_map() {
    let mut m =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = function(&m, "records");
    let entry = m.function(f).unwrap().blocks()[0];
    let later = m.block(entry).unwrap().instructions()[0];
    let tail = m.split_block_before(later, Some("tail".into())).unwrap();
    let args = m.function(f).unwrap().arguments().to_vec();
    let g = m.add_function_with_type("g", Type::Integer(32)).unwrap();
    let x = m.add_argument(g, Type::Integer(32), None).unwrap();
    let p = m
        .add_argument(g, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let copy = m
        .clone_blocks_to_end(
            &[(entry, None), (tail, None)],
            g,
            &[(args[0], x), (args[1], p)],
        )
        .unwrap();
    assert_eq!(copy.debug_records.len(), 6);
    for &(old, new) in &copy.debug_records {
        let old_record = m.debug_record(old).unwrap();
        let new_record = m.debug_record(new).unwrap();
        assert_eq!(new_record.kind, old_record.kind);
        for (&before, &after) in old_record.operands().iter().zip(new_record.operands()) {
            let before = m.operand(before).unwrap().value.unwrap();
            let after = m.operand(after).unwrap().value.unwrap();
            assert_eq!(
                after,
                copy.values
                    .iter()
                    .find(|&&(from, _)| from == before)
                    .map(|&(_, to)| to)
                    .unwrap_or(before)
            );
            let ValueKind::MetadataAsValue(wrapper) = m.value(after).unwrap().kind else {
                continue;
            };
            let wrapper = m.metadata_as_value(wrapper).unwrap();
            assert!(wrapper.scope().is_none() || wrapper.scope() == Some(g));
            if let MetadataAsValueData::Node(node) = wrapper.data() {
                for input in m.debug_argument_list(*node).unwrap().unwrap_or_default() {
                    assert!(
                        m.value_function(input)
                            .unwrap()
                            .is_none_or(|owner| owner == g)
                    );
                }
            }
        }
    }
    let first = m.debug_record(copy.debug_records[0].1).unwrap();
    let operand = m.operand(first.operands()[0]).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper) = m.value(operand).unwrap().kind else {
        panic!()
    };
    let MetadataAsValueData::Value { operand, .. } = m.metadata_as_value(wrapper).unwrap().data()
    else {
        panic!()
    };
    let old_later = m.instruction(later).unwrap().result.unwrap();
    assert_eq!(
        m.operand(*operand).unwrap().value,
        Some(value(&copy, old_later))
    );
    stable(&m);
}

#[test]
fn assignment_ids_stay_shared_between_stores_and_records_in_different_blocks() {
    let text = include_str!("../fixtures/block_clone_assignment.ll")
        .replace("  #dbg_assign", "  br label %tail\ntail:\n  #dbg_assign");
    let mut m = llvm_parse::parse_module(&text).unwrap();
    let f = function(&m, "f");
    let selection: Vec<_> = m
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .map(|&block| (block, None))
        .collect();
    let copy = m.clone_blocks_to_end(&selection, f, &[]).unwrap();
    assert_eq!(copy.assignment_ids.len(), 1);
    let (old_id, fresh) = copy.assignment_ids[0];
    assert_ne!(old_id, fresh);
    assert_eq!(
        m.instruction(copy.instructions[0].1).unwrap().metadata()[0].node,
        fresh
    );
    let record = m.debug_record(copy.debug_records[0].1).unwrap();
    let input = m.operand(record.operands()[3]).unwrap().value.unwrap();
    let ValueKind::MetadataAsValue(wrapper) = m.value(input).unwrap().kind else {
        panic!()
    };
    assert_eq!(
        m.metadata_as_value(wrapper).unwrap().data(),
        &MetadataAsValueData::Node(fresh)
    );
    stable(&m);
}

#[test]
fn partial_regions_keep_external_exits_and_support_explicit_boundary_phi_repair() {
    let mut m = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry: br label %a\na:\n %sum = add i32 %x, 1\n br label %b\nb:\n %product = mul i32 %sum, 2\n br label %join\njoin:\n %phi = phi i32 [%product, %b]\n ret i32 %phi\n}\n").unwrap();
    let f = function(&m, "f");
    let blocks = m.function(f).unwrap().blocks().to_vec();
    let product = m
        .instruction(m.block(blocks[2]).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let phi = m.block(blocks[3]).unwrap().instructions()[0];
    let copy = m
        .clone_blocks_to_end(&[(blocks[1], None), (blocks[2], None)], f, &[])
        .unwrap();
    assert_eq!(
        m.successors(copy.blocks[0].1).unwrap(),
        vec![copy.blocks[1].1]
    );
    assert_eq!(m.successors(copy.blocks[1].1).unwrap(), vec![blocks[3]]);
    m.set_phi_incomings(
        phi,
        &[
            (product, blocks[2]),
            (value(&copy, product), copy.blocks[1].1),
        ],
    )
    .unwrap();
    stable(&m);
}

#[test]
fn late_failure_rolls_back_every_block_metadata_use_name_and_hint() {
    let mut m =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = function(&m, "records");
    let entry = m.function(f).unwrap().blocks()[0];
    let later = m.block(entry).unwrap().instructions()[0];
    let tail = m.split_block_before(later, Some("tail".into())).unwrap();
    let args = m.function(f).unwrap().arguments().to_vec();
    let g = m
        .add_function_with_type("wrong_return", Type::Integer(64))
        .unwrap();
    let x = m.add_argument(g, Type::Integer(32), None).unwrap();
    let p = m
        .add_argument(g, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let hint = m.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    m.set_use_list_target(hint, UseListTarget::Value(args[0]))
        .unwrap();
    assert!(m.use_list_order_is_active(hint).unwrap());
    let before = format!("{m:?}");
    assert_eq!(
        m.clone_blocks_to_end(
            &[
                (entry, Some("failed_entry".into())),
                (tail, Some("failed_tail".into()))
            ],
            g,
            &[(args[0], x), (args[1], p)]
        ),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{m:?}"), before);
    assert!(m.function(g).unwrap().blocks().is_empty());
    assert!(m.use_list_order_is_active(hint).unwrap());
}

#[cfg(debug_assertions)]
#[test]
fn duplicate_mixed_foreign_and_owned_selections_fail_and_empty_maps_are_noops() {
    let mut m =
        llvm_parse::parse_module("define void @f() { ret void }\ndefine void @g() { ret void }\n")
            .unwrap();
    let f = function(&m, "f");
    let g = function(&m, "g");
    let a = m.function(f).unwrap().blocks()[0];
    let b = m.function(g).unwrap().blocks()[0];
    let av = m.block(a).unwrap().value;
    let before = format!("{m:?}");
    assert_eq!(
        m.clone_blocks_to_end(&[], f, &[]).unwrap(),
        RegionClone::default()
    );
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(
        m.clone_blocks_to_end(&[(a, None), (a, None)], f, &[]),
        Err(IrError::InvalidBlockOrder)
    );
    assert_eq!(
        m.clone_blocks_to_end(&[(a, None), (b, None)], f, &[]),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        m.clone_blocks_to_end(&[(a, None)], f, &[(av, av)]),
        Err(IrError::ConflictingValueMapping)
    );
    let mut foreign = Module::new();
    let foreign_f = foreign.add_function("foreign");
    let foreign_b = foreign.append_block(foreign_f, None).unwrap();
    assert!(m.clone_blocks_to_end(&[(foreign_b, None)], f, &[]).is_err());
    assert!(m.clone_blocks_to_end(&[(a, None)], foreign_f, &[]).is_err());
    assert!(
        m.clone_blocks_to_end(&[], f, &[(av, foreign.block(foreign_b).unwrap().value)])
            .is_err()
    );
    assert_eq!(format!("{m:?}"), before);
    stable(&m);
}

#[test]
fn invoke_unwind_and_callbr_regions_remap_internal_edges_and_edge_results() {
    for (source, name) in [
        (
            include_str!("../fixtures/value_graph_landingpad.ll"),
            "exception",
        ),
        (include_str!("../fixtures/callbr_result_edges.ll"), "f"),
    ] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, name);
        let selection: Vec<_> = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .map(|&block| (block, None))
            .collect();
        let copy = m.clone_blocks_to_end(&selection, f, &[]).unwrap();
        for &(before, after) in &copy.blocks {
            let expected: Vec<_> = m
                .successors(before)
                .unwrap()
                .iter()
                .map(|target| {
                    copy.blocks
                        .iter()
                        .find(|&&(old, _)| old == *target)
                        .unwrap()
                        .1
                })
                .collect();
            assert_eq!(m.successors(after).unwrap(), expected);
        }
        stable(&m);
    }
}

#[test]
fn native_large_region_preserves_chain_links_without_source_construction() {
    let mut m = Module::new();
    let f = m.add_function("source");
    let blocks: Vec<_> = (0..1024)
        .map(|_| m.append_block(f, None).unwrap())
        .collect();
    for (index, &block) in blocks.iter().enumerate() {
        if let Some(&next) = blocks.get(index + 1) {
            m.append_instruction_with_operands(
                block,
                Opcode::Br,
                None,
                InstructionData::Plain,
                &[m.block(next).unwrap().value],
            )
            .unwrap();
        } else {
            m.append_instruction_with_operands(
                block,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[],
            )
            .unwrap();
        }
    }
    let g = m.add_function("copy");
    let selection: Vec<_> = blocks.iter().map(|&block| (block, None)).collect();
    let copy = m.clone_blocks_to_end(&selection, g, &[]).unwrap();
    assert_eq!(copy.blocks.len(), blocks.len());
    assert_eq!(copy.instructions.len(), blocks.len());
    assert_eq!(copy.values.len(), blocks.len());
    for (index, &(_, block)) in copy.blocks.iter().enumerate() {
        let expected: Vec<_> = copy
            .blocks
            .get(index + 1)
            .map(|&(_, block)| block)
            .into_iter()
            .collect();
        assert_eq!(m.successors(block).unwrap(), expected);
    }
    stable(&m);
}
