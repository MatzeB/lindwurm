use llparse::llvm_ir::{BlockId, Constant, IrError, Module, Opcode, OperandId, Type, ValueId};
use llparse::{llvm_parse, llvm_print};
use std::collections::HashMap;

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

fn blocks(module: &Module) -> (llparse::llvm_ir::FunctionId, Vec<BlockId>) {
    let (id, f) = module.functions().find(|(_, f)| !f.declaration).unwrap();
    (id, f.blocks().to_vec())
}

fn last_slot(module: &Module, block: BlockId) -> OperandId {
    module
        .instruction(*module.block(block).unwrap().instructions().last().unwrap())
        .unwrap()
        .operands()[0]
}

#[test]
fn diamond_repair_accepts_broken_input_ssa_and_preserves_existing_handles() {
    let mut module = llvm_parse::parse_module_unverified(
        "define i32 @f(i1 %c) {\n\
        entry:\nbr i1 %c, label %left, label %right\n\
        left:\n%x = add i32 1, 2\nbr label %merge\n\
        right:\n%y = add i32 3, 4\nbr label %merge\n\
        merge:\nret i32 %x\n}\n",
    )
    .unwrap();
    assert_eq!(module.verify(), Err(IrError::NonDominatingUse));
    let (f, b) = blocks(&module);
    let values: Vec<_> = [b[1], b[2]]
        .iter()
        .map(|&b| {
            module
                .instruction(module.block(b).unwrap().instructions()[0])
                .unwrap()
                .result
                .unwrap()
        })
        .collect();
    let slot = last_slot(&module, b[3]);
    let phis = module
        .repair_ssa_uses(
            f,
            Type::Integer(32),
            &[(b[1], values[0]), (b[2], values[1])],
            &[slot, slot],
        )
        .unwrap();
    assert_eq!(phis.len(), 1);
    assert_eq!(module.instruction(phis[0]).unwrap().parent, b[3]);
    assert_eq!(
        module.operand(slot).unwrap().value,
        module.instruction(phis[0]).unwrap().result
    );
    for &value in &values {
        assert_eq!(module.value(value).unwrap().uses().len(), 1);
    }
    stable(&module);
}

#[test]
fn loop_uses_read_incoming_values_before_local_end_definitions() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i1 %c) {\nentry:\nbr label %loop\n\
        loop:\n%use = add i32 0, 4\n%next = add i32 0, 1\nbr i1 %c, label %loop, label %exit\n\
        exit:\nret i32 %next\n}\n",
    )
    .unwrap();
    let (f, b) = blocks(&module);
    let instructions = module.block(b[1]).unwrap().instructions().to_vec();
    let next = module.instruction(instructions[1]).unwrap().result.unwrap();
    let zero = module.add_literal_constant(Type::Integer(32), "0").unwrap();
    let slots = [
        module.instruction(instructions[0]).unwrap().operands()[0],
        module.instruction(instructions[1]).unwrap().operands()[0],
        last_slot(&module, b[2]),
    ];
    let added = module
        .repair_ssa_uses(f, Type::Integer(32), &[(b[0], zero), (b[1], next)], &slots)
        .unwrap();
    assert_eq!(added.len(), 1);
    let phi = module.instruction(added[0]).unwrap();
    let result = phi.result.unwrap();
    assert_eq!(module.operand(slots[0]).unwrap().value, Some(result));
    assert_eq!(module.operand(slots[1]).unwrap().value, Some(result));
    assert_eq!(module.operand(slots[2]).unwrap().value, Some(next));
    let incoming: Vec<_> = phi
        .phi_incomings()
        .unwrap()
        .map(|i| module.operand(i.value).unwrap().value.unwrap())
        .collect();
    assert_eq!(incoming, [zero, next]);
    stable(&module);
}

#[test]
fn phi_uses_read_predecessor_ends_and_preserve_parallel_pairs() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i1 %c, i32 %selector) {\n\
        entry:\nbr i1 %c, label %left, label %right\n\
        left:\nswitch i32 %selector, label %merge [i32 1, label %merge]\n\
        right:\nbr label %merge\n\
        merge:\n%p = phi i32 [0, %left], [0, %left], [0, %right]\nret i32 %p\n}\n",
    )
    .unwrap();
    let (f, b) = blocks(&module);
    let p = module.block(b[3]).unwrap().instructions()[0];
    let original = module.instruction(p).unwrap().operands().to_vec();
    let uses = [original[0], original[2], original[4]];
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let two = module.add_literal_constant(Type::Integer(32), "2").unwrap();
    assert!(
        module
            .repair_ssa_uses(f, Type::Integer(32), &[(b[1], one), (b[2], two)], &uses)
            .unwrap()
            .is_empty()
    );
    assert_eq!(module.instruction(p).unwrap().operands(), original);
    let values: Vec<_> = uses
        .iter()
        .map(|&s| module.operand(s).unwrap().value.unwrap())
        .collect();
    assert_eq!(values, [one, one, two]);
    stable(&module);
}

#[test]
fn missing_paths_use_undef_and_identical_definitions_collapse_planned_phis() {
    for (spelling, both, expected_phis) in [("7", false, 1), ("7", true, 0), ("undef", false, 0)] {
        let mut module = llvm_parse::parse_module("define i32 @f(i1 %c) {\nentry:\nbr i1 %c, label %left, label %right\nleft:\nbr label %merge\nright:\nbr label %merge\nmerge:\nret i32 0\n}\n").unwrap();
        let (f, b) = blocks(&module);
        let value = module
            .add_literal_constant(Type::Integer(32), spelling)
            .unwrap();
        let mut definitions = vec![(b[1], value)];
        if both {
            definitions.push((b[2], value));
        }
        let slot = last_slot(&module, b[3]);
        let phis = module
            .repair_ssa_uses(f, Type::Integer(32), &definitions, &[slot])
            .unwrap();
        assert_eq!(phis.len(), expected_phis);
        if expected_phis == 0 {
            assert_eq!(module.operand(slot).unwrap().value, Some(value));
        } else {
            let incoming: Vec<_> = module
                .instruction(phis[0])
                .unwrap()
                .phi_incomings()
                .unwrap()
                .map(|i| module.operand(i.value).unwrap().value.unwrap())
                .collect();
            assert_eq!(incoming[0], value);
            assert_eq!(
                module.value(incoming[1]).unwrap().constant,
                Some(Constant::Undef)
            );
        }
        stable(&module);
    }
    let mut module =
        llvm_parse::parse_module("define i32 @f() {\nentry:\nret i32 0\ndead:\nret i32 0\n}\n")
            .unwrap();
    let (f, b) = blocks(&module);
    let slots = [last_slot(&module, b[0]), last_slot(&module, b[1])];
    assert!(
        module
            .repair_ssa_uses(f, Type::Integer(32), &[], &slots)
            .unwrap()
            .is_empty()
    );
    for slot in slots {
        assert_eq!(
            module
                .value(module.operand(slot).unwrap().value.unwrap())
                .unwrap()
                .constant,
            Some(Constant::Undef)
        );
    }
    stable(&module);
}

#[test]
fn invalid_definitions_and_late_constant_operand_errors_preserve_the_graph() {
    let mut module = llvm_parse::parse_module("define void @f(i1 %c, i32 %selector) {\nentry:\nbr i1 %c, label %left, label %right\nleft:\nbr label %merge\nright:\nbr label %merge\nmerge:\nswitch i32 %selector, label %exit [i32 0, label %exit]\nexit:\nret void\n}\n").unwrap();
    let (f, b) = blocks(&module);
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let two = module.add_literal_constant(Type::Integer(32), "2").unwrap();
    let switch = module.block(b[3]).unwrap().instructions()[0];
    let slot = module.instruction(switch).unwrap().operands()[2];
    let before = stable(&module);
    let original_uses: Vec<_> = [one, two]
        .iter()
        .map(|&v| module.value(v).unwrap().uses().to_vec())
        .collect();
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[1], one), (b[1], two)], &[slot]),
        Err(IrError::InvalidSsaDefinition)
    );
    // This fails only after a PHI has been allocated and its inputs linked.
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[1], one), (b[2], two)], &[slot]),
        Err(IrError::InvalidSwitch)
    );
    for (&value, uses) in [one, two].iter().zip(original_uses) {
        assert_eq!(module.value(value).unwrap().uses(), uses);
    }
    assert_eq!(stable(&module), before);
    let mut foreign = Module::new();
    let foreign_value = foreign
        .add_literal_constant(Type::Integer(32), "1")
        .unwrap();
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[1], foreign_value)], &[slot]),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.repair_ssa_uses(f, Type::Token, &[], &[slot]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn invoke_results_require_availability_on_all_registered_outgoing_edges() {
    let mut module = llvm_parse::parse_module("declare i32 @g()\ndeclare i32 @personality(...)\ndefine i32 @f() personality ptr @personality {\nentry:\n%r = invoke i32 @g() to label %normal unwind label %unwind\nnormal:\nbr label %exit\nexit:\nret i32 %r\nunwind:\n%lp = landingpad {ptr, i32} cleanup\nresume {ptr, i32} %lp\n}\n").unwrap();
    let (f, b) = blocks(&module);
    let result = module
        .instruction(module.block(b[0]).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let slot = last_slot(&module, b[2]);
    let before = stable(&module);
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[0], result)], &[slot]),
        Err(IrError::NonDominatingUse)
    );
    assert_eq!(stable(&module), before);
    assert!(
        module
            .repair_ssa_uses(f, Type::Integer(32), &[(b[1], result)], &[slot])
            .unwrap()
            .is_empty()
    );
    stable(&module);
}

#[test]
fn reconstruction_supports_pointer_float_vector_and_aggregate_values() {
    for spelling in [
        "float",
        "ptr addrspace(2)",
        "<2 x i32>",
        "<vscale x 2 x i64>",
        "{i32, ptr}",
        "[2 x i8]",
    ] {
        let source = format!(
            "define {spelling} @f(i1 %c, {spelling} %a, {spelling} %b) {{\nentry:\nbr i1 %c, label %left, label %right\nleft:\nbr label %merge\nright:\nbr label %merge\nmerge:\nret {spelling} %a\n}}\n"
        );
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let (f, b) = blocks(&module);
        let arguments = module.function(f).unwrap().arguments().to_vec();
        let ty = module.value(arguments[1]).unwrap().ty.clone();
        let slot = last_slot(&module, b[3]);
        let phis = module
            .repair_ssa_uses(
                f,
                ty,
                &[(b[1], arguments[1]), (b[2], arguments[2])],
                &[slot],
            )
            .unwrap();
        assert_eq!(phis.len(), 1, "{source}");
        stable(&module);
    }
}

#[test]
fn no_op_repair_preserves_use_order_directives() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\nbr label %body\nbody:\n%probe = add i32 %x, %x\nret i32 %x\nuselistorder i32 %x, {2, 1, 0}\n}\n").unwrap();
    let (f, b) = blocks(&module);
    let value = module.function(f).unwrap().arguments()[0];
    let slot = last_slot(&module, b[1]);
    let before = stable(&module);
    assert!(
        module
            .repair_ssa_uses(f, Type::Integer(32), &[(b[0], value)], &[slot])
            .unwrap()
            .is_empty()
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn call_constraints_and_musttail_neighbors_are_validated_after_repair() {
    let mut module = llvm_parse::parse_module("declare void @llvm.test(i32 immarg)\ndefine void @f(i1 %c) {\nentry:\nbr i1 %c, label %left, label %right\nleft:\nbr label %merge\nright:\nbr label %merge\nmerge:\ncall void @llvm.test(i32 1)\nret void\n}\n").unwrap();
    let (f, b) = blocks(&module);
    let one = module.add_literal_constant(Type::Integer(32), "1").unwrap();
    let two = module.add_literal_constant(Type::Integer(32), "2").unwrap();
    let call = module.block(b[3]).unwrap().instructions()[0];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    let before = stable(&module);
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[1], one), (b[2], two)], &[slot]),
        Err(IrError::InvalidCall)
    );
    assert_eq!(stable(&module), before);

    let mut module = llvm_parse::parse_module("declare i32 @g(i32)\ndefine i32 @f(i32 %x) {\nentry:\nbr label %body\nbody:\n%r = musttail call i32 @g(i32 %x)\nret i32 %r\n}\n").unwrap();
    let (f, b) = blocks(&module);
    let argument = module.function(f).unwrap().arguments()[0];
    let slot = last_slot(&module, b[1]);
    let before = stable(&module);
    assert_eq!(
        module.repair_ssa_uses(f, Type::Integer(32), &[(b[0], argument)], &[slot]),
        Err(IrError::InvalidCall)
    );
    assert_eq!(stable(&module), before);
}

fn evaluate(
    module: &Module,
    value: ValueId,
    registers: &HashMap<ValueId, Option<i32>>,
) -> Option<i32> {
    match &module.value(value).unwrap().constant {
        Some(Constant::Undef) => None,
        Some(Constant::Integer(value)) => Some(value.to_bigint().to_string().parse().unwrap()),
        _ => registers[&value],
    }
}

#[test]
fn generated_cycles_and_merges_preserve_reaching_definitions_along_cfg_walks() {
    for seed in 0..64 {
        let mask = seed * 73 % 512;
        let mut edges = [vec![1, 2], vec![], vec![], vec![]];
        let mut source = String::from(
            "define void @f(i1 %c, i32 %selector) {\nentry:\n%probe0 = add i32 0, 0\nbr i1 %c, label %b1, label %b2\n",
        );
        for (block, targets) in edges.iter_mut().enumerate().skip(1) {
            for target in 1..4 {
                if mask & (1 << ((block - 1) * 3 + target - 1)) != 0 {
                    targets.push(target);
                }
            }
            source.push_str(&format!("b{block}:\n%probe{block} = add i32 0, 0\n"));
            if targets.is_empty() {
                source.push_str("ret void\n");
            } else {
                source.push_str(&format!("switch i32 %selector, label %b{} [", targets[0]));
                for (case, target) in targets.iter().enumerate().skip(1) {
                    source.push_str(&format!("i32 {case}, label %b{target} "));
                }
                source.push_str("]\n");
            }
        }
        source.push_str("}\n");
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let (f, b) = blocks(&module);
        let probes: Vec<_> = b
            .iter()
            .map(|&b| {
                module
                    .instruction(module.block(b).unwrap().instructions()[0])
                    .unwrap()
                    .operands()[0]
            })
            .collect();
        let eleven = module
            .add_literal_constant(Type::Integer(32), "11")
            .unwrap();
        let twenty_two = module
            .add_literal_constant(Type::Integer(32), "22")
            .unwrap();
        module
            .repair_ssa_uses(
                f,
                Type::Integer(32),
                &[(b[1], eleven), (b[2], twenty_two)],
                &probes,
            )
            .unwrap();
        module.verify().unwrap();
        let mut pending = vec![(0, None, None, HashMap::new(), 0)];
        while let Some((block, predecessor, expected, mut registers, depth)) = pending.pop() {
            let mut simultaneous = Vec::new();
            for &id in module.block(b[block]).unwrap().instructions() {
                let instruction = module.instruction(id).unwrap();
                if instruction.opcode != Opcode::Phi {
                    break;
                }
                let selected = instruction
                    .phi_incomings()
                    .unwrap()
                    .find(|incoming| {
                        module.operand(incoming.predecessor).unwrap().value
                            == predecessor.map(|p: usize| module.block(b[p]).unwrap().value)
                    })
                    .unwrap();
                let value = module.operand(selected.value).unwrap().value.unwrap();
                simultaneous.push((
                    instruction.result.unwrap(),
                    evaluate(&module, value, &registers),
                ));
            }
            registers.extend(simultaneous);
            let value = module.operand(probes[block]).unwrap().value.unwrap();
            assert_eq!(
                evaluate(&module, value, &registers),
                expected,
                "seed {seed}, block {block}, depth {depth}"
            );
            let outgoing = match block {
                1 => Some(11),
                2 => Some(22),
                _ => expected,
            };
            if depth < 6 {
                for &target in &edges[block] {
                    pending.push((target, Some(block), outgoing, registers.clone(), depth + 1));
                }
            }
        }
        stable(&module);
    }
}
