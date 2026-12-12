// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Constant, IrError, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) {
    module.verify().unwrap();
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn callbr_results_are_available_on_default_and_indirect_edges_and_after_edge_splitting() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [entry, fallthrough, indirect, join] = <[_; 4]>::try_from(f.blocks()).unwrap();
    let callbr = module.block(entry).unwrap().instructions()[0];
    let result = module.instruction(callbr).unwrap().result.unwrap();
    let phi = module.block(indirect).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands();
    let cfg = module.control_flow_graph(function).unwrap();
    let info = cfg.dominance_info().unwrap();
    assert_eq!(info.function(), function);
    assert!(info.value_available_on_edge(result, entry, 0).unwrap());
    assert!(info.value_available_on_edge(result, entry, 1).unwrap());
    assert!(info.value_available_on_edge(result, indirect, 0).unwrap());
    assert!(info.value_dominates_use(result, slots[0]).unwrap());
    assert!(info.value_dominates_use(result, slots[1]).unwrap());
    let call_target = module.instruction(callbr).unwrap().operands()[0];
    assert!(!info.value_dominates_use(result, call_target).unwrap());
    let merged = module.block(join).unwrap().instructions()[0];
    assert!(
        info.value_dominates_use(result, module.instruction(merged).unwrap().operands()[2])
            .unwrap()
    );
    assert!(info.dominator_tree().unwrap().dominates(entry, indirect));
    let split = module.split_edge(entry, 0, None).unwrap();
    assert_eq!(module.successors(entry).unwrap(), [split, indirect]);
    assert_eq!(module.successors(split).unwrap(), [fallthrough]);
    stable(&module);
}

#[test]
fn callbr_parallel_edges_can_both_feed_their_successor_phi() {
    let module = llvm_parse::parse_module("define i32 @f() {\nentry:\n %r = callbr i32 asm \"\", \"=r,!i\"() to label %join [label %join]\njoin:\n %p = phi i32 [ %r, %entry ], [ %r, %entry ]\n ret i32 %p\n}\n").unwrap();
    stable(&module);
    let (function, f) = module.functions().next().unwrap();
    let entry = f.blocks()[0];
    let result = module
        .instruction(module.block(entry).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let info = module.dominance_info(function).unwrap();
    assert!(info.value_available_on_edge(result, entry, 0).unwrap());
    assert!(info.value_available_on_edge(result, entry, 1).unwrap());
}

#[test]
fn bypass_paths_still_prevent_callbr_result_uses_and_phi_queries_use_individual_edges() {
    let mut module = llvm_parse::parse_module("define i32 @f(i1 %condition) {\nentry:\n br i1 %condition, label %call, label %bypass\ncall:\n %r = callbr i32 asm \"\", \"=r,!i\"() to label %normal [label %indirect]\nnormal:\n br label %join\nindirect:\n br label %join\nbypass:\n br label %join\njoin:\n %p = phi i32 [ %r, %normal ], [ %r, %indirect ], [ 0, %bypass ]\n ret i32 %p\n}\n").unwrap();
    let (function, f) = module.functions().next().unwrap();
    let callbr = module.block(f.blocks()[1]).unwrap().instructions()[0];
    let result = module.instruction(callbr).unwrap().result.unwrap();
    let phi = module.block(f.blocks()[5]).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    let info = module.dominance_info(function).unwrap();
    assert!(info.value_dominates_use(result, slots[0]).unwrap());
    assert!(info.value_dominates_use(result, slots[2]).unwrap());
    assert!(!info.value_dominates_use(result, slots[4]).unwrap());
    assert!(!info.value_dominates_use(result, slots[5]).unwrap());
    module.set_operand(slots[4], result).unwrap();
    assert_eq!(module.verify(), Err(IrError::NonDominatingUse));
}

#[test]
fn invoke_normal_edge_checks_allow_dominated_backedges_and_ignore_dead_predecessors() {
    let source = "declare i32 @callee()\ndeclare i32 @personality(...)\ndefine i32 @f(i1 %condition) personality ptr @personality {\nentry:\n %r = invoke i32 @callee() to label %normal unwind label %unwind\nnormal:\n %p = phi i32 [ %r, %entry ], [ %r, %normal ], [ 0, %dead ]\n br i1 %condition, label %normal, label %exit\nexit:\n ret i32 %r\nunwind:\n %lp = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %lp\ndead:\n br label %normal\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let (function, f) = module.functions().nth(2).unwrap();
    let invoke = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(invoke).unwrap().result.unwrap();
    let phi = module.block(f.blocks()[1]).unwrap().instructions()[0];
    let info = module.dominance_info(function).unwrap();
    for &slot in module.instruction(phi).unwrap().operands() {
        assert!(info.value_dominates_use(result, slot).unwrap());
    }
    assert!(
        info.value_available_on_edge(result, f.blocks()[0], 0)
            .unwrap()
    );
    assert!(
        !info
            .value_available_on_edge(result, f.blocks()[0], 1)
            .unwrap()
    );
    assert!(
        info.value_available_on_edge(result, f.blocks()[1], 0)
            .unwrap()
    );
    assert!(
        info.value_available_on_edge(result, f.blocks()[1], 1)
            .unwrap()
    );
    let resume = module.block(f.blocks()[3]).unwrap().instructions()[1];
    // An ordinary result inserted before invoke is available on both paths;
    // the invoke result itself is available only on its normal edge.
    assert!(
        info.insertion_point_dominates_use(
            invoke,
            module.instruction(resume).unwrap().operands()[0]
        )
        .unwrap()
    );
    assert!(
        !info
            .value_dominates_use(result, module.instruction(resume).unwrap().operands()[0])
            .unwrap()
    );
    stable(&module);
    let bypass = source
        .replace(
            "entry:\n %r = invoke",
            "entry:\n br i1 %condition, label %invoke, label %dead\ninvoke:\n %r = invoke",
        )
        .replace("[ %r, %entry ]", "[ %r, %invoke ]");
    assert!(
        llvm_parse::parse_module(&bypass)
            .unwrap_err()
            .message
            .contains("NonDominatingUse")
    );
}

#[cfg(debug_assertions)]
#[test]
fn edge_availability_distinguishes_invoke_paths_bypasses_dead_edges_and_scope_errors() {
    let source = "declare i32 @callee()\ndeclare i32 @personality(...)\ndefine i32 @f(i1 %condition) personality ptr @personality {\nentry:\n br i1 %condition, label %invoke, label %bypass\ninvoke:\n %result = invoke i32 @callee() to label %normal unwind label %unwind\nbypass:\n br label %normal\nnormal:\n %merged = phi i32 [%result, %invoke], [0, %bypass], [0, %dead]\n br label %exit\nexit:\n ret i32 %merged\nunwind:\n %exception = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %exception\ndead:\n %deadvalue = add i32 1, 2\n br label %normal\n}\ndefine i32 @other(i32 %x) {\notherentry:\n ret i32 %x\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let (function, f) = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("f"))
        .unwrap();
    let [entry, invoke, bypass, normal, exit, _unwind, dead] =
        <[_; 7]>::try_from(f.blocks()).unwrap();
    let result = module
        .instruction(module.block(invoke).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let merged = module
        .instruction(module.block(normal).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let dead_value = module
        .instruction(module.block(dead).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let (_, other) = module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some("other"))
        .unwrap();
    let mut foreign = Module::new();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 0).unwrap();
    let foreign_function = foreign.add_function("foreign");
    let foreign_block = foreign.append_block(foreign_function, None).unwrap();
    let info = module.dominance_info(function).unwrap();
    assert!(info.value_available_on_edge(result, invoke, 0).unwrap());
    assert!(!info.value_available_on_edge(result, invoke, 1).unwrap());
    assert!(!info.value_available_on_edge(result, bypass, 0).unwrap());
    // The result is available on the invoke edge but is unavailable after a
    // normal destination that can be reached through the bypass.
    assert!(!info.value_available_on_edge(result, normal, 0).unwrap());
    assert!(info.value_available_on_edge(merged, normal, 0).unwrap());
    assert!(!info.value_available_on_edge(result, entry, 0).unwrap());
    assert!(!info.value_available_on_edge(dead_value, normal, 0).unwrap());
    assert!(info.value_available_on_edge(result, dead, 0).unwrap());
    assert!(info.value_available_on_edge(dead_value, dead, 0).unwrap());
    assert_eq!(
        info.value_available_on_edge(result, invoke, 2),
        Err(IrError::InvalidEdgeSelection)
    );
    assert_eq!(
        info.value_available_on_edge(result, exit, 0),
        Err(IrError::InvalidEdgeSelection)
    );
    assert_eq!(
        info.value_available_on_edge(other.arguments()[0], invoke, 0),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.value_available_on_edge(result, other.blocks()[0], 0),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.value_available_on_edge(foreign_value, invoke, 0),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        info.value_available_on_edge(result, foreign_block, 0),
        Err(IrError::ForeignHandle)
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn queries_accept_unfilled_body_slots_and_report_scope_and_owner_errors() {
    let mut module = Module::new();
    let function = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let pointer = module
        .add_argument(function, Type::Pointer { address_space: 0 }, None)
        .unwrap();
    let entry = module.append_block(function, None).unwrap();
    let load = module
        .append_instruction(entry, Opcode::Load, Some((TypeRef::I32, None)), 1)
        .unwrap();
    let ret = module
        .append_instruction(entry, Opcode::Ret, None, 1)
        .unwrap();
    let load_slot = module.instruction(load).unwrap().operands()[0];
    let ret_slot = module.instruction(ret).unwrap().operands()[0];
    let loaded = module.instruction(load).unwrap().result.unwrap();
    let literal = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let aggregate = module
        .add_aggregate_constant(
            Type::Array {
                count: 1,
                element: TypeRef::I32,
            },
            vec![literal],
        )
        .unwrap();
    let Some(Constant::Aggregate(slots)) = module.value(aggregate).unwrap().constant() else {
        panic!()
    };
    let aggregate_slot = slots[0];
    let other = module.add_function("other");
    let other_arg = module.add_argument(other, Type::Integer(32), None).unwrap();
    let other_block = module.append_block(other, None).unwrap();
    let other_anchor = module
        .append_instruction(other_block, Opcode::Ret, None, 0)
        .unwrap();
    let declaration = module.add_function("declaration");
    let mut foreign = Module::new();
    let foreign_value = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    let foreign_function = foreign.add_function("foreign");
    let foreign_block = foreign.append_block(foreign_function, None).unwrap();
    let foreign_anchor = foreign
        .append_instruction(foreign_block, Opcode::Ret, None, 0)
        .unwrap();
    assert_eq!(module.operand_use_block(load_slot).unwrap(), entry);
    assert_eq!(
        module.operand_use_block(aggregate_slot),
        Err(IrError::InvalidDominanceUse)
    );
    let info = module.dominance_info(function).unwrap();
    assert!(info.insertion_point_dominates_use(load, load_slot).unwrap());
    assert!(!info.insertion_point_dominates_use(ret, load_slot).unwrap());
    assert!(info.insertion_point_dominates_use(ret, ret_slot).unwrap());
    assert_eq!(
        info.insertion_point_dominates_use(load, aggregate_slot),
        Err(IrError::InvalidDominanceUse)
    );
    assert_eq!(
        info.insertion_point_dominates_use(other_anchor, ret_slot),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.insertion_point_dominates_use(foreign_anchor, ret_slot),
        Err(IrError::ForeignHandle)
    );
    assert!(info.value_dominates_use(pointer, load_slot).unwrap());
    assert!(info.value_dominates_use(loaded, ret_slot).unwrap());
    assert!(!info.value_dominates_use(loaded, load_slot).unwrap());
    assert_eq!(
        info.value_dominates_use(literal, aggregate_slot),
        Err(IrError::InvalidDominanceUse)
    );
    assert_eq!(
        info.value_dominates_use(other_arg, ret_slot),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        info.value_dominates_use(foreign_value, ret_slot),
        Err(IrError::ForeignHandle)
    );
    assert!(
        module
            .dominance_info(declaration)
            .unwrap()
            .dominator_tree()
            .is_none()
    );
}

#[test]
fn phi_use_blocks_need_predecessors_but_not_filled_incoming_values() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let entry = module.append_block(f, None).unwrap();
    let block = module.append_block(f, None).unwrap();
    let phi = module
        .append_instruction(block, Opcode::Phi, Some((TypeRef::I32, None)), 4)
        .unwrap();
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    module
        .set_operand(slots[1], module.block(entry).unwrap().value)
        .unwrap();
    assert_eq!(module.operand_use_block(slots[0]), Ok(entry));
    assert_eq!(module.operand_use_block(slots[1]), Ok(entry));
    assert_eq!(module.operand_use_block(slots[2]), Err(IrError::BrokenLink));
    assert_eq!(module.operand_use_block(slots[3]), Err(IrError::BrokenLink));
}

#[test]
fn insertion_point_queries_match_actual_results_at_every_anchor_and_phi_edge() {
    use llparse::llvm_ir::{InstructionData, IntegerFlags};
    let mut module=llvm_parse::parse_module("define i32 @f(i1 %c, i32 %x) {\nentry:\n br i1 %c, label %left, label %right\nleft:\n %a = add i32 %x, 1\n switch i32 %x, label %join [i32 0, label %join]\nright:\n %b = sub i32 %x, 1\n br label %join\njoin:\n %p = phi i32 [%a, %left], [%a, %left], [%b, %right], [0, %dead]\n %sum = add i32 %p, %x\n br i1 %c, label %loop, label %exit\nloop:\n %iv = phi i32 [%sum, %join], [%next, %loop]\n %next = add i32 %iv, 1\n br i1 %c, label %loop, label %exit\nexit:\n %result = phi i32 [%sum, %join], [%next, %loop]\n ret i32 %result\ndead:\n %unused = add i32 %x, 5\n br label %join\n}\n").unwrap();
    let (function, f) = module.functions().next().unwrap();
    let blocks = f.blocks().to_vec();
    let instructions: Vec<_> = blocks
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .collect();
    let slots: Vec<_> = instructions
        .iter()
        .flat_map(|&i| module.instruction(i).unwrap().operands().iter().copied())
        .collect();
    let anchors: Vec<_> = instructions
        .iter()
        .copied()
        .filter(|&i| module.instruction(i).unwrap().opcode != Opcode::Phi)
        .collect();
    for &slot in &slots {
        let operand = module.operand(slot).unwrap();
        let llparse::llvm_ir::OperandOwner::Instruction(owner) = operand.owner else {
            unreachable!()
        };
        let instruction = module.instruction(owner).unwrap();
        let expected = if instruction.opcode == Opcode::Phi {
            let predecessor = module
                .operand(instruction.operands()[operand.index | 1])
                .unwrap()
                .value
                .unwrap();
            let llparse::llvm_ir::ValueKind::Block(b) = module.value(predecessor).unwrap().kind
            else {
                unreachable!()
            };
            b
        } else {
            instruction.parent
        };
        assert_eq!(module.operand_use_block(slot).unwrap(), expected);
    }
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let mut checked = 0;
    for anchor in anchors {
        let before = llvm_print::print_module(&module).unwrap();
        let info = module.dominance_info(function).unwrap();
        let predicted: Vec<_> = slots
            .iter()
            .map(|&slot| info.insertion_point_dominates_use(anchor, slot).unwrap())
            .collect();
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
        let inserted = module
            .insert_instruction_with_operands_before(
                anchor,
                Opcode::Add,
                Some((TypeRef::I32, None)),
                InstructionData::IntegerArithmetic(IntegerFlags::default()),
                &[one, one],
            )
            .unwrap();
        module.verify().unwrap();
        let result = module.instruction(inserted).unwrap().result.unwrap();
        let info = module.dominance_info(function).unwrap();
        for (&slot, &expected) in slots.iter().zip(&predicted) {
            assert_eq!(
                info.value_dominates_use(result, slot).unwrap(),
                expected,
                "{anchor:?} {slot:?}"
            );
            checked += 1;
        }
        module.erase_instruction(inserted).unwrap();
    }
    assert!(checked > 400);
    stable(&module);
}

#[test]
fn cached_invoke_edge_queries_agree_with_edge_removal_across_generated_cfgs() {
    use llparse::llvm_ir::{CallProperties, InstructionData, IntegerFlags};
    for seed in 0..64_u64 {
        let mut module = Module::new();
        let callee = module
            .add_function_signature("callee", Type::Integer(32), false, true)
            .unwrap();
        let callee = module.function(callee).unwrap().value;
        let function = module.add_function("f");
        let condition = module
            .add_argument(function, Type::Integer(1), None)
            .unwrap();
        let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
        let blocks: Vec<_> = (0..8)
            .map(|_| module.append_block(function, None).unwrap())
            .collect();
        let targets: Vec<_> = blocks
            .iter()
            .map(|&block| module.block(block).unwrap().value)
            .collect();
        let mut state = seed + 1;
        let mut probes = Vec::new();
        let mut result = None;
        for (index, &block) in blocks.iter().enumerate() {
            let probe = module
                .append_instruction_with_operands(
                    block,
                    Opcode::Add,
                    Some((TypeRef::I32, None)),
                    InstructionData::IntegerArithmetic(IntegerFlags::default()),
                    &[zero, zero],
                )
                .unwrap();
            probes.push(module.instruction(probe).unwrap().operands()[0]);
            state = state.wrapping_mul(6364136223846793005).wrapping_add(1);
            if index == 1 {
                let invoke = module
                    .append_instruction_with_operands(
                        block,
                        Opcode::Invoke,
                        Some((TypeRef::I32, None)),
                        InstructionData::Call(Some(CallProperties::new(TypeRef::I32, vec![]))),
                        &[callee, targets[2], targets[3 + state as usize % 5]],
                    )
                    .unwrap();
                result = module.instruction(invoke).unwrap().result;
            } else if index == 7 {
                module
                    .append_instruction_with_operands(
                        block,
                        Opcode::Ret,
                        None,
                        InstructionData::Plain,
                        &[],
                    )
                    .unwrap();
            } else {
                let first = if index == 0 && seed.is_multiple_of(2) {
                    2
                } else {
                    index + 1
                };
                let second = if seed.is_multiple_of(2) {
                    2 + state as usize % 6
                } else {
                    1 + state as usize % 7
                };
                module
                    .append_instruction_with_operands(
                        block,
                        Opcode::Br,
                        None,
                        InstructionData::Plain,
                        &[condition, targets[first], targets[second]],
                    )
                    .unwrap();
            }
        }
        // The CFG is complete; EH pad repair is deliberately outside this
        // value-availability query. Compare an independent graph definition of
        // normal-edge dominance with the cached predecessor/tree calculation.
        let cfg = module.control_flow_graph(function).unwrap();
        let info = cfg.dominance_info().unwrap();
        let tree = info.dominator_tree().unwrap();
        let bypass = cfg.reachable_without_edge(blocks[1], 0).unwrap();
        for (&block, &slot) in blocks.iter().zip(&probes) {
            let expected = !tree.is_reachable(block)
                || tree.is_reachable(blocks[1]) && !bypass.contains(&block);
            assert_eq!(
                info.value_dominates_use(result.unwrap(), slot).unwrap(),
                expected,
                "seed {seed}, block {block:?}"
            );
            for edge in 0..cfg.successors(block).unwrap().len() {
                let expected_edge = if !tree.is_reachable(block) {
                    true
                } else if block == blocks[1] {
                    edge == 0
                } else {
                    expected
                };
                assert_eq!(
                    info.value_available_on_edge(result.unwrap(), block, edge)
                        .unwrap(),
                    expected_edge,
                    "seed {seed}, block {block:?}, edge {edge}"
                );
            }
        }
    }
}
