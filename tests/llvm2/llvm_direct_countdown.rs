use llparse::llvm_ir::{
    BlockId, BranchOperands, FunctionId, IcmpPredicate, InstructionId, IntegerConstantFold, Module,
    Opcode, Type, ValueId, ValueKind,
};
use llparse::llvm_passes::{reduce_simple_countdown, x86_strength_reduce};
use llparse::{llvm_parse, llvm_print};
use num_traits::ToPrimitive;
use std::collections::HashMap;

fn function(module: &Module) -> FunctionId {
    module.functions().find(|(_, f)| !f.declaration).unwrap().0
}
fn block(module: &Module, name: &str) -> BlockId {
    module
        .function(function(module))
        .unwrap()
        .blocks()
        .iter()
        .copied()
        .find(|&b| module.name(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn instruction(module: &Module, name: &str) -> InstructionId {
    module
        .block(block(module, "loop"))
        .unwrap()
        .instructions()
        .iter()
        .copied()
        .find(|&i| {
            module
                .instruction(i)
                .unwrap()
                .result
                .is_some_and(|v| module.name(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn normalized(mut module: Module) -> String {
    let locals: Vec<_> = module
        .values()
        .filter(|(_, v)| {
            matches!(
                v.kind,
                ValueKind::Argument { .. } | ValueKind::Instruction(_) | ValueKind::Block(_)
            )
        })
        .map(|(id, _)| id)
        .collect();
    for id in locals {
        module.set_name(id, None).unwrap();
    }
    stable(&module)
}
fn source(bits: u32, step: i32, predicate: &str, reversed: bool) -> String {
    let operands = if reversed {
        "%limit, %next"
    } else {
        "%next, %limit"
    };
    let destinations = if predicate == "ne" {
        "label %loop, label %exit"
    } else {
        "label %exit, label %loop"
    };
    format!(
        "define void @f(i{bits} %start, i{bits} %limit) {{\nentry:\n br label %loop\nloop:\n %i = phi i{bits} [%start, %entry], [%next, %loop]\n %next = add i{bits} %i, {step}\n %stop = icmp {predicate} i{bits} {operands}\n br i1 %stop, {destinations}\nexit:\n ret void\n}}\n"
    )
}

#[test]
fn branching_entry_without_a_distance_matches_python_and_preserves_body_handles() {
    let source = include_str!("../fixtures/strength_reduce_preheader.ll");
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let before: Vec<_> = module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .map(|&i| {
            (
                i,
                module.instruction(i).unwrap().result,
                module.instruction(i).unwrap().operands().to_vec(),
            )
        })
        .collect();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    for (id, result, slots) in before {
        assert_eq!(module.instruction(id).unwrap().result, result);
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
    }
    let text = stable(&module);
    assert!(!reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(stable(&module), text);
    let expected =
        llvm_parse::parse(include_str!("../fixtures/python_passes/preheader.ll")).unwrap();
    assert_eq!(normalized(module), normalized(expected));
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let report = x86_strength_reduce(&mut module, f).unwrap();
    // The general formula solution makes the countdown, as in Python.
    assert!(report.changed());
}

// A small graph interpreter, independent of recurrence analysis or rewrite
// planning. Execute actual block/operand links and report termination time.
// A cap distinguishes nontermination for these finite-state test programs.
fn execute(module: &Module, args: &[u64], cap: usize) -> Option<usize> {
    let f = module.function(function(module)).unwrap();
    let mut environment: HashMap<ValueId, u64> = f
        .arguments()
        .iter()
        .copied()
        .zip(args.iter().copied())
        .collect();
    let eval = |value: ValueId, environment: &HashMap<ValueId, u64>| {
        if let Some(value) = environment.get(&value) {
            return *value;
        }
        let IntegerConstantFold::Value(n) = module.fold_integer_constant(value).unwrap() else {
            panic!("expected integer")
        };
        let Type::Integer(bits) = module.value(value).unwrap().ty else {
            panic!("expected integer type")
        };
        (n.to_bigint().to_i64().unwrap() as u64) & ((1_u64 << bits) - 1)
    };
    let mut current = f.blocks()[0];
    let mut previous = None;
    let mut iterations = 0;
    for _ in 0..cap {
        let ids = module.block(current).unwrap().instructions();
        let mut phis = Vec::new();
        for &id in ids
            .iter()
            .take_while(|&&i| module.instruction(i).unwrap().opcode == Opcode::Phi)
        {
            let i = module.instruction(id).unwrap();
            let incoming = i
                .phi_incomings()
                .unwrap()
                .find(|p| {
                    module.operand(p.predecessor).unwrap().value
                        == previous.map(|b| module.block(b).unwrap().value)
                })
                .unwrap();
            phis.push((
                i.result.unwrap(),
                eval(
                    module.operand(incoming.value).unwrap().value.unwrap(),
                    &environment,
                ),
            ));
        }
        environment.extend(phis);
        let mut destination = None;
        for &id in ids {
            let i = module.instruction(id).unwrap();
            let inputs: Vec<_> = i
                .operands()
                .iter()
                .map(|&s| module.operand(s).unwrap().value.unwrap())
                .collect();
            let result = match i.opcode {
                Opcode::Phi => continue,
                Opcode::Add | Opcode::Sub => {
                    let Type::Integer(bits) = module.value(i.result.unwrap()).unwrap().ty else {
                        panic!("expected integer")
                    };
                    let (a, b) = (eval(inputs[0], &environment), eval(inputs[1], &environment));
                    if module.name(i.result.unwrap()).unwrap() == Some("next") {
                        iterations += 1;
                    }
                    Some(
                        (if i.opcode == Opcode::Add {
                            a.wrapping_add(b)
                        } else {
                            a.wrapping_sub(b)
                        }) & ((1_u64 << bits) - 1),
                    )
                }
                Opcode::ICmp => {
                    let equal = eval(inputs[0], &environment) == eval(inputs[1], &environment);
                    Some(u64::from(match i.icmp_predicate().unwrap() {
                        IcmpPredicate::Eq => equal,
                        IcmpPredicate::Ne => !equal,
                        _ => panic!("unexpected predicate"),
                    }))
                }
                Opcode::Br => {
                    let slot = match i.branch_operands().unwrap() {
                        BranchOperands::Unconditional { destination } => destination,
                        BranchOperands::Conditional {
                            condition,
                            true_destination,
                            false_destination,
                        } => {
                            if eval(
                                module.operand(condition).unwrap().value.unwrap(),
                                &environment,
                            ) != 0
                            {
                                true_destination
                            } else {
                                false_destination
                            }
                        }
                    };
                    let ValueKind::Block(next) = module
                        .value(module.operand(slot).unwrap().value.unwrap())
                        .unwrap()
                        .kind
                    else {
                        panic!("expected block")
                    };
                    destination = Some(next);
                    None
                }
                Opcode::Ret => return Some(iterations),
                _ => panic!("unsupported interpreter opcode"),
            };
            if let Some(value) = result {
                environment.insert(i.result.unwrap(), value);
            }
        }
        previous = Some(current);
        current = destination.unwrap();
    }
    None
}

#[test]
fn direct_rewrite_preserves_actual_graph_execution_for_small_modular_domains() {
    for bits in 2..=4 {
        let bound = 1_u64 << bits;
        for step in [-3, -1, 1, 2, 3] {
            for (predicate, reversed) in [("eq", false), ("eq", true), ("ne", false)] {
                let source = source(bits, step, predicate, reversed);
                let original = llvm_parse::parse(&source).unwrap();
                let mut rewritten = llvm_parse::parse(&source).unwrap();
                let f = function(&rewritten);
                assert!(reduce_simple_countdown(&mut rewritten, f).unwrap());
                for start in 0..bound {
                    for limit in 0..bound {
                        assert_eq!(
                            execute(&original, &[start, limit], 3 * bound as usize + 5),
                            execute(&rewritten, &[start, limit], 3 * bound as usize + 5),
                            "i{bits} step={step} start={start} limit={limit} {predicate}"
                        );
                    }
                }
                assert!(!reduce_simple_countdown(&mut rewritten, f).unwrap());
                stable(&rewritten);
            }
        }
    }
}

#[test]
fn direct_patterns_with_external_uses_flags_metadata_or_variant_limits_decline_unchanged() {
    let original = source(32, 1, "eq", false);
    for text in [
        original.replace("add i32 %i, 1", "add nsw i32 %i, 1"),
        original.replace("icmp eq", "icmp samesign eq"),
        original.replace("%next = add", "%extra = add i32 %i, 2\n %next = add"),
        original.replace("%stop = icmp", "%extra = add i32 %next, 2\n %stop = icmp"),
        original.replace("add i32 %i, 1", "add i32 %i, 1, !custom !{}"),
        original.replace(
            "%stop = icmp eq i32 %next, %limit",
            "%local = add i32 %i, %limit\n %stop = icmp eq i32 %next, %local",
        ),
        original.replace("%next, %limit", "%next, 0"),
        original.replace("%next, %limit", "%next, poison"),
        original.replace("[%start, %entry]", "[undef, %entry]"),
        original.replace("add i32 %i, 1", "add i32 %i, 0"),
    ] {
        let mut module = llvm_parse::parse(&text).unwrap();
        let f = function(&module);
        let before = stable(&module);
        let values = module.values().count();
        let slots = module.operands().count();
        assert!(!reduce_simple_countdown(&mut module, f).unwrap(), "{text}");
        assert_eq!(stable(&module), before);
        assert_eq!(module.values().count(), values);
        assert_eq!(module.operands().count(), slots);
    }
}

#[test]
fn arbitrary_widths_and_constant_starts_use_modular_initial_distances() {
    for bits in [1, 7, 32, 128] {
        let source = source(bits, 1, "eq", false).replace("[%start, %entry]", "[1, %entry]");
        let mut module = llvm_parse::parse(&source).unwrap();
        let f = function(&module);
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        let entry = module.block(block(&module, "entry")).unwrap();
        assert_eq!(
            module.instruction(entry.instructions()[0]).unwrap().opcode,
            Opcode::Sub
        );
        stable(&module);
    }
    for (stride, expected) in [
        ("18446744073709551616", "-18446744073709551616"),
        (
            "170141183460469231731687303715884105728",
            "-170141183460469231731687303715884105728",
        ),
    ] {
        let source = source(128, 1, "eq", false)
            .replace("add i128 %i, 1", &format!("add i128 %i, {stride}"));
        let mut module = llvm_parse::parse(&source).unwrap();
        let f = function(&module);
        assert!(reduce_simple_countdown(&mut module, f).unwrap());
        let update = module.instruction(instruction(&module, "next")).unwrap();
        let step = module.operand(update.operands()[1]).unwrap().value.unwrap();
        assert!(
            matches!(module.fold_integer_constant(step).unwrap(),IntegerConstantFold::Value(n) if n.to_string()==expected)
        );
        stable(&module);
    }
    let source = source(7, 3, "eq", false)
        .replace("[%start, %entry]", "[125, %entry]")
        .replace("%next, %limit", "%next, 5");
    let mut module = llvm_parse::parse(&source).unwrap();
    let f = function(&module);
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    let phi = module.instruction(instruction(&module, "i")).unwrap();
    let incoming = phi.phi_incomings().unwrap().nth(1).unwrap();
    let initial = module.operand(incoming.value).unwrap().value.unwrap();
    assert!(
        matches!(module.fold_integer_constant(initial).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==8.into())
    );
    stable(&module);
}

#[test]
fn separate_latches_keep_side_effects_and_use_available_preheader_computations() {
    let source = "declare void @observe()\ndefine void @f(i32 %start, i32 %limit) {\nentry:\n %bound = add i32 %limit, 7\n br label %loop\nloop:\n %i = phi i32 [%start, %entry], [%next, %latch]\n call void @observe()\n br label %latch\nlatch:\n %next = sub i32 %i, 3\n call void @observe()\n %stop = icmp ne i32 %bound, %next\n br i1 %stop, label %loop, label %exit\nexit:\n ret void\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let f = function(&module);
    let body: Vec<_> = module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect();
    let before: Vec<_> = body
        .iter()
        .map(|&id| {
            (
                id,
                module.instruction(id).unwrap().result,
                module.instruction(id).unwrap().parent,
            )
        })
        .collect();
    let update = body
        .iter()
        .copied()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Sub)
        .unwrap();
    let calls: Vec<_> = body
        .iter()
        .copied()
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::Call)
        .map(|id| (id, module.instruction(id).unwrap().operands().to_vec()))
        .collect();
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    for (id, result, parent) in before {
        assert_eq!(module.instruction(id).unwrap().result, result);
        assert_eq!(module.instruction(id).unwrap().parent, parent);
    }
    for (id, slots) in calls {
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
    }
    let update = module.instruction(update).unwrap();
    assert_eq!(update.opcode, Opcode::Add);
    let stride = module.operand(update.operands()[1]).unwrap().value.unwrap();
    assert!(
        matches!(module.fold_integer_constant(stride).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==3.into())
    );
    let entry = module.block(block(&module, "entry")).unwrap();
    assert_eq!(entry.instructions().len(), 3);
    assert_eq!(
        module.instruction(entry.instructions()[1]).unwrap().opcode,
        Opcode::Sub
    );
    stable(&module);
    assert!(!reduce_simple_countdown(&mut module, f).unwrap());
}

#[test]
fn same_start_and_limit_fold_the_initial_distance_and_declines_do_not_split_entry_edges() {
    let source = source(7, 3, "eq", false).replace("%next, %limit", "%next, %start");
    let mut module = llvm_parse::parse(&source).unwrap();
    let f = function(&module);
    assert!(reduce_simple_countdown(&mut module, f).unwrap());
    assert_eq!(
        module
            .block(block(&module, "entry"))
            .unwrap()
            .instructions()
            .len(),
        1
    );
    let phi = module.instruction(instruction(&module, "i")).unwrap();
    let incoming = phi.phi_incomings().unwrap().nth(1).unwrap();
    let initial = module.operand(incoming.value).unwrap().value.unwrap();
    assert!(
        matches!(module.fold_integer_constant(initial).unwrap(),IntegerConstantFold::Value(n) if n.to_bigint()==0.into())
    );
    stable(&module);
    for text in [
        include_str!("../fixtures/strength_reduce_preheader.ll")
            .replace("add i64 %i, 1", "add nsw i64 %i, 1"),
        include_str!("../fixtures/strength_reduce_preheader.ll")
            .replace("%stop = icmp", "%used = add i64 %i, 4\n %stop = icmp"),
    ] {
        let mut module = llvm_parse::parse(&text).unwrap();
        let f = function(&module);
        let before = stable(&module);
        let order = module.function(f).unwrap().blocks().to_vec();
        assert!(!reduce_simple_countdown(&mut module, f).unwrap());
        assert_eq!(stable(&module), before);
        assert_eq!(module.function(f).unwrap().blocks(), order);
    }
}
