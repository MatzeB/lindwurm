use llparse::llvm_analysis::recurrence::MinMaxKind;
use llparse::llvm_ir::{
    Constant, DataLayout, FunctionId, InstructionId, IntegerConstantFold, IntegerFlags, Module,
    Opcode, Type, ValueId, ValueKind,
};
use llparse::llvm_passes::{
    lsr_expand::{ExpansionError, IncrementDirection, InstructionEmitter, RecurrenceRequest},
    x86_default_data_layout,
};
use llparse::{llvm_parse, llvm_print};
#[path = "../examples/support/emitter_smoke.rs"]
mod emitter_smoke;
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    let f = m.function(f).unwrap();
    f.arguments()
        .iter()
        .copied()
        .chain(f.blocks().iter().flat_map(|&b| {
            m.block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| m.instruction(i).unwrap().result)
        }))
        .find(|&v| m.name(v).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, v: ValueId) -> InstructionId {
    let ValueKind::Instruction(i) = m.value(v).unwrap().kind else {
        panic!("instruction")
    };
    i
}
fn end(m: &Module, f: FunctionId) -> InstructionId {
    *m.block(*m.function(f).unwrap().blocks().last().unwrap())
        .unwrap()
        .instructions()
        .last()
        .unwrap()
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let s = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&s).unwrap()).unwrap(),
        s
    );
    s
}

#[test]
#[ignore = "Pins cast sharing beyond Python's six-instruction scan, removed for Python parity"]
fn stable_arithmetic_reuses_a_dominating_setup_and_its_cast() {
    let source = "define i64 @f(i32 noundef %n, i1 %choose) {
entry:
 %base = add i32 %n, -1
 %wide = zext i32 %base to i64
 br i1 %choose, label %left, label %right
left: ret i64 %wide
right: ret i64 0
}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let n = value(&m, f, "n");
    let base = value(&m, f, "base");
    let wide = value(&m, f, "wide");
    let left = m.function(f).unwrap().blocks()[1];
    let before = *m.block(left).unwrap().instructions().last().unwrap();
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let minus = e.integer_constant(32, -1).unwrap();
    let reused = e.binary(Opcode::Add, n, minus, before).unwrap();
    assert_eq!(reused, base);
    assert_eq!(
        e.cast(Opcode::ZExt, reused, Type::Integer(64), before)
            .unwrap(),
        wide
    );
    assert!(e.inserted().is_empty());
    e.module().verify().unwrap();
}

#[test]
fn binary_reuse_is_limited_to_the_instructions_just_before_as_in_python() {
    // Python's `_binop` only looks at the six instructions before the insertion point (`_scan`):
    // an identical instruction in a dominating block or further up is not found, and a new one
    // is emitted.
    for (opcode, name) in [
        (Opcode::Add, "add"),
        (Opcode::Sub, "sub"),
        (Opcode::Mul, "mul"),
        (Opcode::Shl, "shl"),
        (Opcode::LShr, "lshr"),
        (Opcode::UDiv, "udiv"),
    ] {
        let source = format!(
            "define i8 @f(i8 noundef %n, i1 %choose) {{
entry: %existing = {name} i8 %n, 3
 br i1 %choose, label %left, label %right
left: ret i8 %existing
right: ret i8 0
}}"
        );
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let n = value(&m, f, "n");
        let existing = value(&m, f, "existing");
        let before = end(&m, f);
        let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
        let rhs = e.integer_constant(8, 3).unwrap();
        assert_ne!(e.binary(opcode, n, rhs, before).unwrap(), existing);
        assert_eq!(e.inserted().len(), 1);
        e.module().verify().unwrap();
    }
    let source = "define i8 @f(i8 noundef %n) {\nentry:\n %existing=add i8 %n,255\n".to_owned()
        + &(0..10)
            .map(|i| format!(" %noise{i}=xor i8 %n,{i}\n"))
            .collect::<String>()
        + " ret i8 %n\n}";
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "f");
    let n = value(&m, f, "n");
    let existing = value(&m, f, "existing");
    let before = end(&m, f);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let minus = e.integer_constant(8, -1).unwrap();
    assert_ne!(e.binary(Opcode::Add, n, minus, before).unwrap(), existing);
    assert_eq!(e.inserted().len(), 1);
    e.module().verify().unwrap();
}

#[test]
fn dominating_binary_reuse_respects_promises_metadata_choices_and_sibling_blocks() {
    const INPUT: &str = "define i8 @f(i8 noundef %n, i1 %choose) {
entry:
 %existing = add i8 %n, 3
 br i1 %choose, label %left, label %right
left: ret i8 %existing
right: ret i8 0
}";
    let sibling = INPUT
        .replace(" %existing = add i8 %n, 3\n", "")
        .replace("left: ret", "left: %existing = add i8 %n, 3\n ret");
    let independent = INPUT
        .replace(
            " %existing =",
            " %first=freeze i8 undef\n %second=freeze i8 undef\n %existing =",
        )
        .replace("%existing = add i8 %n", "%existing = add i8 %first");
    let later = INPUT.replace(" %existing =", " %marker=add i8 %n,0\n %existing =");
    let cases = [
        (INPUT.replace("add i8", "add nsw i8"), "n", false),
        (INPUT.replace("add i8", "add nuw i8"), "n", false),
        (
            INPUT.replace("%n, 3\n", "%n, 3, !annotation !0\n") + "\n!0 = !{!\"keep\"}\n",
            "n",
            false,
        ),
        (INPUT.replace("i8 noundef %n", "i8 %n"), "n", false),
        (INPUT.replace("%n, 3", "%n, 4"), "n", false),
        (
            INPUT.replace("%existing = add", "%existing = sub"),
            "n",
            false,
        ),
        (sibling, "n", false),
        (independent, "second", false),
        (later, "n", true),
    ];
    for (index, (source, root, early)) in cases.into_iter().enumerate() {
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let n = value(&m, f, root);
        let existing = value(&m, f, "existing");
        let before = if early {
            instruction(&m, value(&m, f, "marker"))
        } else {
            end(&m, f)
        };
        let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
        let rhs = e.integer_constant(8, 3).unwrap();
        assert_ne!(
            e.binary(Opcode::Add, n, rhs, before).unwrap(),
            existing,
            "case {index}"
        );
        e.module().verify().unwrap();
    }
}

#[test]
fn new_global_reuse_checks_availability_at_the_hoisted_point() {
    let input = "define i32 @f(i32 noundef %n, i8 %trips) {
entry: br label %loop
loop:
 %i=phi i8 [0,%entry],[%next,%latch]
 %existing=add i32 %n,-1
 br label %latch
latch:
 %next=add i8 %i,1
 %done=icmp eq i8 %next,%trips
 br i1 %done,label %exit,label %loop
exit: ret i32 %existing
}";
    let mut m = llvm_parse::parse_module(input).unwrap();
    let f = function(&m, "f");
    let n = value(&m, f, "n");
    let old = value(&m, f, "existing");
    let before = instruction(&m, value(&m, f, "next"));
    let entry = m.function(f).unwrap().blocks()[0];
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let rhs = e.integer_constant(32, -1).unwrap();
    let new = e.binary(Opcode::Add, n, rhs, before).unwrap();
    assert_ne!(new, old);
    assert_eq!(
        e.module()
            .instruction(instruction(e.module(), new))
            .unwrap()
            .parent,
        entry
    );
    e.module().verify().unwrap();
}

#[test]
fn emission_produces_linked_loop_ir_and_checks_llvm_when_configured() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_expand_emitter.ll")).unwrap();
    emitter_smoke::run(&mut m).unwrap();
    let text = stable(&m);
    assert!(text.contains("lsr.iv"));
    assert!(text.contains("getelementptr i8"));
    assert!(text.contains("select i1"));
    assert!(text.contains("udiv i64"));
    if let Some(opt) = std::env::var_os("LLVM_OPT") {
        let path =
            std::env::temp_dir().join(format!("llparse-native-emitter-{}.ll", std::process::id()));
        std::fs::write(&path, &text).unwrap();
        let result = std::process::Command::new(opt)
            .args(["-passes=verify", "-disable-output"])
            .arg(&path)
            .output()
            .unwrap();
        std::fs::remove_file(path).unwrap();
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
    }
}
#[test]
fn folds_constants_reuses_plain_ops_and_hoists_only_available_values() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_expand_emitter.ll")).unwrap();
    let f = function(&m, "arithmetic");
    let a = value(&m, f, "a");
    let b = value(&m, f, "b");
    let next = instruction(&m, value(&m, f, "next"));
    let entry = m.function(f).unwrap().blocks()[0];
    let iv = value(&m, f, "iv");
    let anchor = *m.block(entry).unwrap().instructions().last().unwrap();
    let flagged = m
        .insert_instruction_with_operands_before(
            anchor,
            Opcode::Add,
            Some((Type::Integer(64), Some("flagged".into()))),
            llparse::llvm_ir::InstructionData::IntegerArithmetic(IntegerFlags {
                nsw: true,
                ..Default::default()
            }),
            &[a, b],
        )
        .unwrap();
    let flagged_value = m.instruction(flagged).unwrap().result.unwrap();
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let plain = e.binary(Opcode::Add, a, b, anchor).unwrap();
    assert_ne!(plain, flagged_value);
    let sum = e.binary(Opcode::Add, a, b, next).unwrap();
    assert_eq!(
        e.module()
            .instruction(instruction(e.module(), sum))
            .unwrap()
            .parent,
        entry
    );
    // The hoisted instruction is found from the same preheader anchor.
    let anchor = *e
        .module()
        .block(entry)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    assert_eq!(e.binary(Opcode::Add, a, b, anchor).unwrap(), sum);
    let two = e.integer_constant(64, 2).unwrap();
    let local = e.binary(Opcode::Mul, iv, two, next).unwrap();
    assert_eq!(
        e.module()
            .instruction(instruction(e.module(), local))
            .unwrap()
            .parent,
        e.module().instruction(next).unwrap().parent
    );
    assert_eq!(e.binary(Opcode::Mul, iv, two, next).unwrap(), local);
    let negative = e.integer_constant(128, -1).unwrap();
    let amount = e.integer_constant(128, 127).unwrap();
    let folded = e.binary(Opcode::LShr, negative, amount, next).unwrap();
    assert_eq!(
        e.module().fold_integer_constant(folded).unwrap(),
        IntegerConstantFold::Value(1.into())
    );
    let minus = e.integer_constant(8, -1).unwrap();
    let wide = e
        .cast(Opcode::ZExt, minus, Type::Integer(64), next)
        .unwrap();
    assert_eq!(
        e.module().fold_integer_constant(wide).unwrap(),
        IntegerConstantFold::Value(255.into())
    );
    let signed = e
        .cast(Opcode::SExt, minus, Type::Integer(64), next)
        .unwrap();
    assert_eq!(
        e.module().fold_integer_constant(signed).unwrap(),
        IntegerConstantFold::Value((-1).into())
    );
    let two8 = e.integer_constant(8, 2).unwrap();
    for (opcode, expected) in [
        (Opcode::Add, 1),
        (Opcode::Sub, -3),
        (Opcode::Mul, -2),
        (Opcode::UDiv, 127),
    ] {
        let result = e.binary(opcode, minus, two8, next).unwrap();
        assert_eq!(
            e.module().fold_integer_constant(result).unwrap(),
            IntegerConstantFold::Value(expected.into())
        );
    }
    let zero = e.integer_constant(8, 0).unwrap();
    let invalid = e.binary(Opcode::UDiv, minus, zero, next).unwrap();
    assert!(matches!(
        e.module().value(invalid).unwrap().constant,
        Some(Constant::Poison)
    ));
    let truth = e.integer_constant(1, 1).unwrap();
    let sex = e
        .cast(Opcode::SExt, truth, Type::Integer(64), next)
        .unwrap();
    assert_eq!(
        e.module().fold_integer_constant(sex).unwrap(),
        IntegerConstantFold::Value((-1).into())
    );
    let badshift = e.integer_constant(8, 8).unwrap();
    let poison = e.binary(Opcode::Shl, minus, badshift, next).unwrap();
    assert!(matches!(
        e.module().value(poison).unwrap().constant,
        Some(Constant::Poison)
    ));
    stable(e.module());
}
#[test]
fn materializes_counter_links_post_reads_and_reuses_its_cached_phi() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_expand_emitter.ll")).unwrap();
    let f = function(&m, "arithmetic");
    let a = value(&m, f, "a");
    let step = m.add_integer_constant(Type::Integer(64), 2).unwrap();
    let next = instruction(&m, value(&m, f, "next"));
    let header = m.instruction(next).unwrap().parent;
    let ret = end(&m, f);
    let entry = *m
        .block(m.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let request = RecurrenceRequest {
        header,
        ty: Type::Integer(64),
        start: a,
        step,
        direction: IncrementDirection::Subtract,
        increment_before: None,
    };
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let counter = e.recurrence(request.clone()).unwrap();
    let count = e.inserted().len();
    assert_eq!(e.recurrence(request).unwrap(), counter);
    assert_eq!(e.inserted().len(), count);
    let phi = e.module().instruction(counter.phi()).unwrap();
    assert_eq!(phi.opcode, Opcode::Phi);
    assert_eq!(phi.operands().len(), 4);
    let phi_value = phi.result.unwrap();
    assert_eq!(e.counter_value(&counter, next, false).unwrap(), phi_value);
    let early = e.counter_value(&counter, next, true).unwrap();
    assert_eq!(
        e.module()
            .instruction(instruction(e.module(), early))
            .unwrap()
            .opcode,
        Opcode::Sub
    );
    let increment = e
        .module()
        .instruction(counter.increment())
        .unwrap()
        .result
        .unwrap();
    assert_eq!(e.counter_value(&counter, ret, true).unwrap(), increment);
    let count = e.inserted().len();
    assert!(matches!(
        e.counter_value(&counter, entry, false),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert_eq!(e.inserted().len(), count);
    stable(e.module());
    assert!(
        e.module()
            .value(phi_value)
            .unwrap()
            .uses()
            .iter()
            .any(|&slot| e.module().operand(slot).unwrap().owner
                == llparse::llvm_ir::OperandOwner::Instruction(counter.increment()))
    );
}
#[test]
fn invalid_placement_and_failed_partial_conversions_leave_valid_instructions() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_expand_emitter.ll")).unwrap();
    let f = function(&m, "local_step");
    let start = value(&m, f, "start");
    let loaded = value(&m, f, "loaded");
    let phi = instruction(&m, value(&m, f, "iv"));
    let header = m.instruction(phi).unwrap().parent;
    let header_end = *m.block(header).unwrap().instructions().last().unwrap();
    let ret = end(&m, f);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let original = stable(e.module());
    assert!(matches!(
        e.binary(Opcode::Add, start, loaded, header_end),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert!(matches!(
        e.convert(start, Type::Integer(64), phi),
        Err(ExpansionError::InvalidAnchor(_))
    ));
    let pointer = value(e.module(), f, "p");
    assert!(matches!(
        e.convert(pointer, Type::Integer(128), ret),
        Err(ExpansionError::InvalidConversion { .. })
    ));
    // ptrtoint was emitted before discovering that zero extension was required.
    assert!(e.inserted().is_empty());
    assert_eq!(stable(e.module()), original);
    let request = RecurrenceRequest {
        header,
        ty: Type::Integer(64),
        start,
        step: loaded,
        direction: IncrementDirection::Add,
        increment_before: Some(header_end),
    };
    assert!(matches!(
        e.recurrence(request),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert_eq!(stable(e.module()), original);
}
#[test]
fn pointer_geps_preserve_address_spaces_index_semantics_and_non_integrality() {
    let source = "target datalayout = \"e-p:64:64-p1:64:64:64:32-p2:32:32-p3:64:64-ni:3\"\ndefine void @f(ptr %base, ptr addrspace(1) %index32, ptr addrspace(2) %pointer32, ptr addrspace(3) %nonintegral, i64 %offset, i8 %small) {\nentry:\n ret void\n}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let args = m.function(f).unwrap().arguments().to_vec();
    let before = end(&m, f);
    let layout = DataLayout::for_module_with_default(&m, x86_default_data_layout());
    let mut e = InstructionEmitter::new(&mut m, f, &layout).unwrap();
    for (pointer, offset) in [
        (args[0], args[4]),
        (args[1], args[4]),
        (args[2], args[5]),
        (args[3], args[4]),
    ] {
        let result = e.byte_gep(pointer, offset, before).unwrap();
        assert_eq!(
            e.module().value(result).unwrap().ty,
            e.module().value(pointer).unwrap().ty
        );
    }
    let count = e.inserted().len();
    assert!(matches!(
        e.cast(Opcode::PtrToInt, args[3], Type::Integer(64), before),
        Err(ExpansionError::NonIntegralPointer(_))
    ));
    let zero = e.integer_constant(64, 0).unwrap();
    assert!(matches!(
        e.convert(zero, Type::Pointer { address_space: 3 }, before),
        Err(ExpansionError::NonIntegralPointer(_))
    ));
    assert_eq!(e.inserted().len(), count);
    let null = e.null_pointer(Type::Pointer { address_space: 3 }).unwrap();
    assert!(matches!(
        e.module().value(null).unwrap().constant,
        Some(Constant::Null)
    ));
    let text = stable(e.module());
    assert!(text.contains("getelementptr i8, ptr addrspace(2) %pointer32, i8 %small"));
}
#[test]
fn legacy_pointer_input_upgrades_to_opaque_and_byte_geps_preserve_it() {
    let mut m =
        llvm_parse::parse_module("define void @f(i32* %p, i64 %offset) {\nentry:\n ret void\n}")
            .unwrap();
    let f = function(&m, "f");
    let args = m.function(f).unwrap().arguments().to_vec();
    let before = end(&m, f);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let address = e.byte_gep(args[0], args[1], before).unwrap();
    assert_eq!(
        e.module().value(address).unwrap().ty,
        e.module().value(args[0]).unwrap().ty
    );
    assert_eq!(e.inserted().len(), 1);
    stable(e.module());
}
#[test]
fn all_minmax_kinds_emit_typed_compares_and_selects() {
    let mut m =
        llvm_parse::parse_module("define void @f(i8 %a, i8 %b, i8 %c) {\nentry:\n ret void\n}")
            .unwrap();
    let f = function(&m, "f");
    let args = m.function(f).unwrap().arguments().to_vec();
    let before = end(&m, f);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let mut results = Vec::new();
    for &kind in MinMaxKind::ALL {
        results.push((kind, e.min_max(kind, &args, before).unwrap()));
    }
    assert_eq!(e.inserted().len(), 16);
    stable(e.module());
    for a in 0..=255u16 {
        for b in 0..=255u16 {
            let data = [a as u8, b as u8, (a ^ b) as u8];
            let mut values: std::collections::HashMap<_, _> =
                args.iter().copied().zip(data).collect();
            for &id in e.inserted() {
                let inst = e.module().instruction(id).unwrap();
                let inputs: Vec<_> = inst
                    .operands()
                    .iter()
                    .map(|&slot| values[&e.module().operand(slot).unwrap().value.unwrap()])
                    .collect();
                let result = match inst.opcode {
                    Opcode::ICmp => {
                        let predicate = inst.icmp_predicate().unwrap();
                        u8::from(match predicate {
                            llparse::llvm_ir::IcmpPredicate::Sgt => {
                                (inputs[0] as i8) > (inputs[1] as i8)
                            }
                            llparse::llvm_ir::IcmpPredicate::Slt => {
                                (inputs[0] as i8) < (inputs[1] as i8)
                            }
                            llparse::llvm_ir::IcmpPredicate::Ugt => inputs[0] > inputs[1],
                            llparse::llvm_ir::IcmpPredicate::Ult => inputs[0] < inputs[1],
                            _ => panic!("comparison"),
                        })
                    }
                    Opcode::Select => {
                        if inputs[0] != 0 {
                            inputs[1]
                        } else {
                            inputs[2]
                        }
                    }
                    _ => panic!("instruction"),
                };
                values.insert(inst.result.unwrap(), result);
            }
            for &(kind, result) in &results {
                let expected = if kind.is_signed() {
                    let numbers = data.map(|v| v as i8);
                    if kind.is_maximum() {
                        *numbers.iter().max().unwrap() as u8
                    } else {
                        *numbers.iter().min().unwrap() as u8
                    }
                } else if kind.is_maximum() {
                    *data.iter().max().unwrap()
                } else {
                    *data.iter().min().unwrap()
                };
                assert_eq!(values[&result], expected, "{kind:?} {a} {b}");
            }
        }
    }
}

#[test]
fn availability_before_empty_instructions_and_invoke_edges_is_precise() {
    let source = "declare i32 @personality(...)\ndeclare i64 @callee()\ndefine i64 @f() personality ptr @personality {\nentry:\n %v = invoke i64 @callee() to label %normal unwind label %unwind\nnormal:\n ret i64 %v\nunwind:\n %lp = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %lp\n}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    m.verify().unwrap();
    let f = function(&m, "f");
    let v = value(&m, f, "v");
    let invoke = instruction(&m, v);
    let normal = m.function(f).unwrap().blocks()[1];
    let normal_ret = *m.block(normal).unwrap().instructions().last().unwrap();
    let unwind = end(&m, f);
    let pad = instruction(&m, value(&m, f, "lp"));
    let dom = m.dominance_info(f).unwrap();
    assert!(dom.value_available_before(v, normal_ret).unwrap());
    assert!(!dom.value_available_before(v, unwind).unwrap());
    assert!(!dom.value_available_before(v, invoke).unwrap());
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let one = e.integer_constant(64, 1).unwrap();
    e.binary(Opcode::Add, v, one, normal_ret).unwrap();
    let count = e.inserted().len();
    assert!(matches!(
        e.binary(Opcode::Add, v, one, unwind),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert!(matches!(
        e.binary(Opcode::Add, one, one, pad),
        Err(ExpansionError::InvalidAnchor(_))
    ));
    assert_eq!(e.inserted().len(), count);
    stable(e.module());
    // A void return has no operand slots but still admits an insertion query.
    let mut empty =
        llvm_parse::parse_module("define void @g(i64 %x) {\nentry:\n ret void\n}").unwrap();
    let f = function(&empty, "g");
    let x = value(&empty, f, "x");
    let ret = end(&empty, f);
    assert!(
        empty
            .dominance_info(f)
            .unwrap()
            .value_available_before(x, ret)
            .unwrap()
    );
    let mut e = InstructionEmitter::new(&mut empty, f, x86_default_data_layout()).unwrap();
    let one = e.integer_constant(64, 1).unwrap();
    e.binary(Opcode::Add, x, one, ret).unwrap();
    stable(e.module());
}

#[test]
fn failed_phi_completion_rolls_back_cycles_and_the_emitter_can_continue() {
    let source = "define void @f(ptr swifterror %error, ptr %base, i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let error = value(&m, f, "error");
    let base = value(&m, f, "base");
    let header = m.function(f).unwrap().blocks()[1];
    let step = m.add_integer_constant(Type::Integer(64), 1).unwrap();
    let before = stable(&m);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let bad = RecurrenceRequest {
        header,
        ty: Type::Pointer { address_space: 0 },
        start: error,
        step,
        direction: IncrementDirection::Add,
        increment_before: None,
    };
    assert!(e.recurrence(bad.clone()).is_err());
    assert!(e.inserted().is_empty());
    assert_eq!(stable(e.module()), before);
    let good = RecurrenceRequest { start: base, ..bad };
    let counter = e.recurrence(good).unwrap();
    assert_eq!(
        e.module()
            .instruction(counter.phi())
            .unwrap()
            .operands()
            .len(),
        4
    );
    stable(e.module());
}

#[test]
fn conditional_increment_that_cannot_supply_the_backedge_is_rolled_back() {
    let source = r#"
define i64 @f(i1 %take, i1 %again, i64 %numerator, i64 %denominator) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %latch ]
  br i1 %take, label %update, label %latch
update:
  %local = add i64 %iv, 2
  br label %latch
latch:
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
"#;
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let header = m.function(f).unwrap().blocks()[1];
    let at = instruction(&m, value(&m, f, "local"));
    let numerator = value(&m, f, "numerator");
    let denominator = value(&m, f, "denominator");
    let start = m.add_integer_constant(Type::Integer(64), 0).unwrap();
    let step = m.add_integer_constant(Type::Integer(64), 1).unwrap();
    let before = stable(&m);
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let request = RecurrenceRequest {
        header,
        ty: Type::Integer(64),
        start,
        step,
        direction: IncrementDirection::Add,
        increment_before: Some(at),
    };
    assert!(matches!(
        e.recurrence(request.clone()),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert!(e.inserted().is_empty());
    assert_eq!(stable(e.module()), before);
    e.recurrence(RecurrenceRequest {
        increment_before: None,
        ..request
    })
    .unwrap();
    let divided = e.binary(Opcode::UDiv, numerator, denominator, at).unwrap();
    let divided = instruction(e.module(), divided);
    assert_eq!(
        e.module().instruction(divided).unwrap().parent,
        e.module().instruction(at).unwrap().parent
    );
    stable(e.module());
}

#[test]
fn offset_inverses_preserve_source_promises_and_wrap_at_the_scalar_width() {
    for bits in [8u32, 64, 129] {
        for inner_op in [Opcode::Add, Opcode::Sub] {
            let spelling = if inner_op == Opcode::Add {
                "add"
            } else {
                "sub"
            };
            let minimum = -(num_bigint::BigInt::from(1) << (bits - 1));
            let source = format!(
                "define i{bits} @f(i{bits} %x) {{\nentry:\n %plain={spelling} i{bits} %x,7\n %flagged={spelling} nsw i{bits} %x,7\n %wrapped=add i{bits} %x,{minimum}\n ret i{bits} %x\n}}\n"
            );
            let mut m = llvm_parse::parse_module(&source).unwrap();
            let f = function(&m, "f");
            let x = value(&m, f, "x");
            let plain = value(&m, f, "plain");
            let flagged = value(&m, f, "flagged");
            let wrapped = value(&m, f, "wrapped");
            let before = end(&m, f);
            let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
            let seven = e.integer_constant(bits, 7).unwrap();
            let inverse = if inner_op == Opcode::Add {
                Opcode::Sub
            } else {
                Opcode::Add
            };
            assert_eq!(e.binary(inverse, plain, seven, before).unwrap(), x);
            assert_ne!(e.binary(inverse, flagged, seven, before).unwrap(), x);
            let minimum = e.integer_constant(bits, minimum).unwrap();
            assert_eq!(e.binary(Opcode::Add, wrapped, minimum, before).unwrap(), x);
            let offset = e
                .integer_constant(bits, (num_bigint::BigInt::from(1) << bits) - 7)
                .unwrap();
            let original = if inner_op == Opcode::Add {
                plain
            } else {
                flagged
            };
            if inner_op == Opcode::Add {
                assert_eq!(e.binary(Opcode::Add, original, offset, before).unwrap(), x);
            }
            e.module().verify().unwrap();
        }
    }
}

#[test]
#[ignore = "Pins cast sharing beyond Python's six-instruction scan, removed for Python parity"]
fn casts_share_across_reverse_requests_but_not_poison_promises_or_sibling_paths() {
    let source = "@g = global i8 0
 define i64 @other() { %cast=ptrtoint ptr @g to i64\n ret i64 %cast }
 define i64 @f(i64 %x, i32 %y, i1 %c) {
entry:
 %marker=add i64 %x,0
 %flagged=trunc nuw i64 %x to i32
 %negative=zext nneg i32 %y to i64
 br i1 %c,label %left,label %right
left:
 %left_cast=trunc i64 %x to i16
 ret i64 %x
right:
 ret i64 %x
}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let x = value(&m, f, "x");
    let y = value(&m, f, "y");
    let marker = instruction(&m, value(&m, f, "marker"));
    let flagged = value(&m, f, "flagged");
    let negative = value(&m, f, "negative");
    let sibling = value(&m, f, "left_cast");
    let before = end(&m, f);
    let entry_end = *m
        .block(m.instruction(marker).unwrap().parent)
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let global = m
        .globals()
        .find(|(_, g)| m.name(g.value).unwrap() == Some("g"))
        .unwrap()
        .1
        .value;
    let mut e = InstructionEmitter::new(&mut m, f, x86_default_data_layout()).unwrap();
    let late = e
        .cast(Opcode::Trunc, x, Type::Integer(32), entry_end)
        .unwrap();
    let early = e.cast(Opcode::Trunc, x, Type::Integer(32), marker).unwrap();
    assert_eq!(late, early);
    assert_ne!(early, flagged);
    assert_ne!(
        e.cast(Opcode::ZExt, y, Type::Integer(64), before).unwrap(),
        negative
    );
    assert_ne!(
        e.cast(Opcode::Trunc, x, Type::Integer(16), before).unwrap(),
        sibling
    );
    e.cast(Opcode::PtrToInt, global, Type::Integer(64), before)
        .unwrap();
    let snapshot = llvm_print::print_module(e.module()).unwrap();
    assert!(
        e.cast(Opcode::Trunc, x, Type::Integer(128), before)
            .is_err()
    );
    assert_eq!(llvm_print::print_module(e.module()).unwrap(), snapshot);
    e.module().verify().unwrap();
}
