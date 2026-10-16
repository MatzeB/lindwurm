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
        llvm_parse::parse_module(include_str!("fixtures/callbr_result_edges.ll")).unwrap();
    let (function, f) = module.functions().next().unwrap();
    let [entry, fallthrough, indirect, join] = <[_; 4]>::try_from(f.blocks()).unwrap();
    let callbr = module.block(entry).unwrap().instructions()[0];
    let result = module.instruction(callbr).unwrap().result.unwrap();
    let phi = module.block(indirect).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands();
    let cfg = module.control_flow_graph(function).unwrap();
    let info = cfg.dominance_info().unwrap();
    assert_eq!(info.function(), function);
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
    let resume = module.block(f.blocks()[3]).unwrap().instructions()[1];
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
        .append_instruction(entry, Opcode::Load, Some((Type::Integer(32), None)), 1)
        .unwrap();
    let ret = module
        .append_instruction(entry, Opcode::Ret, None, 1)
        .unwrap();
    let load_slot = module.instruction(load).unwrap().operands()[0];
    let ret_slot = module.instruction(ret).unwrap().operands()[0];
    let loaded = module.instruction(load).unwrap().result.unwrap();
    let literal = module.add_literal_constant(Type::Integer(32), "7").unwrap();
    let aggregate = module
        .add_aggregate_constant(
            Type::Array {
                count: 1,
                element: Box::new(Type::Integer(32)),
            },
            vec![literal],
        )
        .unwrap();
    let Some(Constant::Aggregate(slots)) = &module.value(aggregate).unwrap().constant else {
        panic!()
    };
    let aggregate_slot = slots[0];
    let other = module.add_function("other");
    let other_arg = module.add_argument(other, Type::Integer(32), None).unwrap();
    let mut foreign = Module::new();
    let foreign_value = foreign
        .add_literal_constant(Type::Integer(32), "1")
        .unwrap();
    let info = module.dominance_info(function).unwrap();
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
            .dominance_info(other)
            .unwrap()
            .dominator_tree()
            .is_none()
    );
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
        let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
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
                    Some((Type::Integer(32), None)),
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
                        Some((Type::Integer(32), None)),
                        InstructionData::Call(Some(CallProperties::new(Type::Integer(32), vec![]))),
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
        }
    }
}
