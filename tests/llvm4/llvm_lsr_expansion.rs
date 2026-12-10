use llparse::hash::HashSet;
use llparse::llvm_analysis::recurrence::{Expression, LoopRecurrences};
use llparse::llvm_ir::{BlockId, FunctionId, InstructionId, Module, Opcode, Type, ValueId};
use llparse::llvm_transform::{
    self,
    lsr_expand::{ExpansionError, ExpansionInputs, ExpansionOptions, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    m.function(f)
        .unwrap()
        .arguments()
        .iter()
        .copied()
        .chain(m.function(f).unwrap().blocks().iter().flat_map(|&b| {
            m.block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| m.instruction(i).unwrap().result)
        }))
        .find(|&v| m.name_str(v).unwrap() == Some(name))
        .unwrap()
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
}
fn terminator(m: &Module, b: BlockId) -> InstructionId {
    *m.block(b).unwrap().instructions().last().unwrap()
}
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT_FILE: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-expansion-{}-{}.ll",
        std::process::id(),
        NEXT_FILE.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    let result = std::process::Command::new(&opt)
        .args(["-passes=verify", "-disable-output"])
        .arg(&path)
        .output()
        .unwrap();
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    if execute {
        let lli = std::path::Path::new(&opt).with_file_name("lli");
        let result = std::process::Command::new(lli).arg(&path).output().unwrap();
        assert!(
            result.status.success(),
            "exit {:?}: {}",
            result.status.code(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}
#[test]
fn materializes_full_expressions_and_executes_like_original_loops() {
    let source = include_str!("../fixtures/lsr_expand_dag.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let layout = llvm_transform::x86_default_data_layout();
    for (name, header) in [
        ("affine", "loop"),
        ("complex", "loop"),
        ("address", "loop"),
        ("nested", "inner"),
        ("pointer_nested", "inner"),
    ] {
        let f = function(&m, name);
        let header = block(&m, f, header);
        let ret = terminator(&m, block(&m, f, "exit"));
        let slot = m.instruction(ret).unwrap().operands()[0];
        let original = value(&m, f, "answer");
        let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
        let expression = analysis.describe_any(header, original).unwrap().unwrap();
        let data = ExpansionInputs::capture(analysis).unwrap();
        let mut expander = ExpressionExpander::new(&mut m, f, layout, &data).unwrap();
        let replacement = expander
            .expand(&expression, header, ret, &ExpansionOptions::default())
            .unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_ne!(
            replacement, original,
            "{name} must actually materialize its expression"
        );
        let count = expander.inserted().len();
        assert!(count > 0);
        assert_eq!(
            expander
                .expand(&expression, header, ret, &ExpansionOptions::default())
                .unwrap(),
            replacement
        );
        assert_eq!(expander.inserted().len(), count);
        drop(expander);
        m.set_operand(slot, replacement).unwrap();
        m.verify().unwrap_or_else(|e| panic!("{name}: {e}"));
    }
    let mut originals = source
        .lines()
        .filter(|line| !line.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    for name in ["affine", "complex", "address", "nested", "pointer_nested"] {
        originals = originals.replace(&format!("@{name}("), &format!("@original_{name}("));
    }
    let mut text = stable(&m);
    text.push_str(&originals);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut check = 0;
    for seed in 0..64 {
        let n = seed % 7 + 1;
        let inner = seed % 5 + 1;
        let a = seed * 191 - 712;
        let step = seed * 13 - 97;
        for (name, ty, args) in [
            (
                "affine",
                "i64",
                format!("i64 {a}, i64 {step}, i8 {n}, i64 {}", seed * 37 - 127),
            ),
            (
                "complex",
                "i16",
                format!(
                    "i8 {}, i8 {}, i8 {n}, i16 {}",
                    a as i8,
                    step as i8,
                    seed * 131 - 800
                ),
            ),
            (
                "address",
                "ptr",
                format!("ptr inttoptr (i64 4096 to ptr), i64 {a}, i64 {step}, i8 {n}"),
            ),
            (
                "nested",
                "i64",
                format!(
                    "i64 {a}, i64 {step}, i8 {n}, i8 {inner}, i64 {}",
                    seed * 37 - 127
                ),
            ),
            (
                "pointer_nested",
                "ptr",
                format!("ptr inttoptr (i64 4096 to ptr), i64 {a}, i8 {n}, i8 {inner}"),
            ),
        ] {
            text.push_str(&format!("  %old{check} = call {ty} @original_{name}({args})\n  %new{check} = call {ty} @{name}({args})\n  %ok{check} = icmp eq {ty} %old{check}, %new{check}\n"));
            if check > 0 {
                text.push_str(&format!(
                    "  %all{check} = and i1 %all{}, %ok{check}\n",
                    check - 1
                ));
            } else {
                text.push_str("  %all0 = and i1 true, %ok0\n");
            }
            check += 1;
        }
    }
    text.push_str(&format!(
        "  %success = select i1 %all{}, i32 0, i32 1\n  ret i32 %success\n}}\n",
        check - 1
    ));
    llvm_check(&text, true);
}
#[test]
fn post_increment_reads_have_separate_cache_entries_and_positions() {
    let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll")).unwrap();
    let f = function(&m, "affine");
    let header = block(&m, f, "loop");
    let ret = terminator(&m, block(&m, f, "exit"));
    let early = *m
        .block(header)
        .unwrap()
        .instructions()
        .iter()
        .find(|&&i| {
            m.instruction(i)
                .unwrap()
                .result
                .is_some_and(|v| m.name_str(v).unwrap() == Some("next"))
        })
        .unwrap();
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let expression = analysis
        .describe(header, value(&m, f, "iv"))
        .unwrap()
        .unwrap();
    let data = ExpansionInputs::capture(analysis).unwrap();
    let mut e =
        ExpressionExpander::new(&mut m, f, llvm_transform::x86_default_data_layout(), &data)
            .unwrap();
    let pre = e
        .expand(&expression, header, ret, &ExpansionOptions::default())
        .unwrap();
    let post = ExpansionOptions {
        post_increment: HashSet::from_iter([header]),
        ..Default::default()
    };
    let after = e.expand(&expression, header, ret, &post).unwrap();
    assert_ne!(pre, after);
    assert_eq!(e.expand(&expression, header, ret, &post).unwrap(), after);
    assert_eq!(
        e.expand(&expression, header, ret, &ExpansionOptions::default())
            .unwrap(),
        pre
    );
    let alternate = ExpansionOptions {
        increment_positions: llparse::hash::HashMap::from_iter([(header, early)]),
        ..post.clone()
    };
    let earlier = e.expand(&expression, header, ret, &alternate).unwrap();
    assert_eq!(earlier, after);
    assert_eq!(
        e.expand(&expression, header, ret, &alternate).unwrap(),
        earlier
    );
    stable(e.module());
    drop(e);
    let slot = m.instruction(ret).unwrap().operands()[0];
    m.set_operand(slot, after).unwrap();
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    for seed in 0..64u64 {
        let start = seed.wrapping_mul(0x9e3779b97f4a7c15);
        let step = seed.wrapping_mul(997).wrapping_sub(1199);
        let n = seed % 7 + 1;
        let expected = start.wrapping_add(step.wrapping_mul(n));
        text.push_str(&format!("  %result{seed} = call i64 @affine(i64 {start}, i64 {step}, i8 {n}, i64 1)\n  %ok{seed} = icmp eq i64 %result{seed}, {expected}\n"));
        if seed == 0 {
            text.push_str("  %all0 = and i1 true, %ok0\n");
        } else {
            text.push_str(&format!(
                "  %all{seed} = and i1 %all{}, %ok{seed}\n",
                seed - 1
            ));
        }
    }
    text.push_str("  %status = select i1 %all63, i32 0, i32 1\n  ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn newly_emitted_pre_and_post_reads_share_one_counter_and_execute_wrapping_steps() {
    for post_first in [false, true] {
        let mut m =
            llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll")).unwrap();
        let f = function(&m, "affine");
        let header = block(&m, f, "loop");
        let ret = terminator(&m, block(&m, f, "exit"));
        let layout = llvm_transform::x86_default_data_layout();
        let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
        let expression = analysis
            .describe(header, value(&m, f, "iv"))
            .unwrap()
            .unwrap();
        // Do not offer source counters: exercise sharing of newly emitted ones.
        let inputs = ExpansionInputs::from_data(analysis.into_data());
        let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
        let plain = ExpansionOptions::default();
        let post = ExpansionOptions {
            post_increment: HashSet::from_iter([header]),
            ..Default::default()
        };
        let (pre, after) = if post_first {
            let after = expander.expand(&expression, header, ret, &post).unwrap();
            (
                expander.expand(&expression, header, ret, &plain).unwrap(),
                after,
            )
        } else {
            let pre = expander.expand(&expression, header, ret, &plain).unwrap();
            (
                pre,
                expander.expand(&expression, header, ret, &post).unwrap(),
            )
        };
        let phis = expander
            .inserted()
            .iter()
            .filter(|&&i| expander.module().instruction(i).unwrap().opcode == Opcode::Phi)
            .count();
        assert_eq!(phis, 1, "post_first={post_first}");
        let llparse::llvm_ir::ValueKind::Instruction(update) =
            expander.module().value(after).unwrap().kind
        else {
            panic!("expected update");
        };
        let operands = expander.module().instruction(update).unwrap().operands();
        assert_eq!(
            expander.module().operand(operands[0]).unwrap().value,
            Some(pre)
        );
        assert_eq!(
            expander.expand(&expression, header, ret, &post).unwrap(),
            after
        );
        drop(expander);
        m.set_operand(m.instruction(ret).unwrap().operands()[0], after)
            .unwrap();
        let mut text = stable(&m);
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        for seed in 0..32u64 {
            let start = seed.wrapping_mul(0x9e3779b97f4a7c15);
            let step = seed.wrapping_mul(997).wrapping_sub(1199);
            let trips = seed % 7 + 1;
            let expected = start.wrapping_add(step.wrapping_mul(trips));
            text.push_str(&format!(" %r{seed} = call i64 @affine(i64 {start},i64 {step},i8 {trips},i64 1)\n %ok{seed} = icmp eq i64 %r{seed}, {expected}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
        }
        text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
fn post_reads_of_a_shifted_recurrence_allocate_their_own_counter_as_in_python() {
    let mut m = llvm_parse::parse_module(
        "define i8 @f() {
entry:
  br label %loop
loop:
  %iv = phi i8 [-32, %entry], [%next, %loop]
  %next = add i8 %iv, 1
  %again = icmp slt i8 %next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret i8 %iv
}",
    )
    .unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let ret = terminator(&m, block(&m, f, "exit"));
    let iv = value(&m, f, "iv");
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let mut expression = analysis.describe(header, iv).unwrap().unwrap();
    expression.start = analysis
        .expressions_mut()
        .add(&expression.start, &expression.step, -1)
        .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
    let options = ExpansionOptions {
        post_increment: HashSet::from_iter([header]),
        ..Default::default()
    };
    // Python reuses only a counter that is exactly the recurrence; a shifted
    // start gets a counter of its own, whose update is the post-increment read.
    assert_ne!(
        expander.expand(&expression, header, ret, &options).unwrap(),
        iv
    );
    assert!(!expander.inserted().is_empty());
    let mut text = stable(expander.module());
    text.push_str("\ndefine i32 @main() {\n %r = call i8 @f()\n %ok = icmp eq i8 %r, -1\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins reading an enclosing loop's counter with an offset, which Python does not do (`phi_for` reuses the exact phi or makes one); removed for Python parity"]
fn enclosing_constant_offsets_share_a_counter_and_execute_in_both_phases() {
    use llparse::llvm_transform::lsr_expand::InstructionEmitter;
    for pointer in [false, true] {
        for capture in [false, true] {
            for post in [false, true] {
                let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll"))
                    .unwrap();
                let name = if pointer { "pointer_nested" } else { "nested" };
                let f = function(&m, name);
                let outer = block(&m, f, "outer");
                let inner = block(&m, f, "inner");
                let ret = terminator(&m, block(&m, f, "exit"));
                let layout = llvm_transform::x86_default_data_layout();
                let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
                let base = analysis
                    .describe(inner, value(&m, f, if pointer { "p" } else { "i" }))
                    .unwrap()
                    .unwrap();
                let offsets = [4i64, -7, 0, i64::MAX];
                let mut expressions = Vec::new();
                for offset in offsets {
                    let constant = analysis.expressions_mut().constant(64, offset).unwrap();
                    expressions.push(Expression {
                        start: analysis
                            .expressions_mut()
                            .add(&base.start, &constant, 1)
                            .unwrap(),
                        ..base.clone()
                    });
                }
                let inputs = if capture {
                    ExpansionInputs::capture(analysis).unwrap()
                } else {
                    ExpansionInputs::from_data(analysis.into_data())
                };
                let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
                let options = ExpansionOptions {
                    post_increment: if post {
                        HashSet::from_iter([outer])
                    } else {
                        HashSet::default()
                    },
                    ..Default::default()
                };
                let mut values = Vec::new();
                for expression in &expressions {
                    values.push(expander.expand(expression, inner, ret, &options).unwrap());
                }
                let phis = expander
                    .inserted()
                    .iter()
                    .filter(|&&i| expander.module().instruction(i).unwrap().opcode == Opcode::Phi)
                    .count();
                assert_eq!(
                    phis,
                    usize::from(!capture),
                    "pointer={pointer} capture={capture} post={post}\n{}",
                    stable(expander.module())
                );
                drop(expander);
                let ty = m.value(values[0]).unwrap().ty.clone();
                let mut emitter = InstructionEmitter::new(&mut m, f, layout).unwrap();
                let mut sum = emitter.integer_constant(64, 0).unwrap();
                for value in values {
                    let value = emitter.convert(value, Type::Integer(64), ret).unwrap();
                    sum = emitter.binary(Opcode::Add, sum, value, ret).unwrap();
                }
                let sum = emitter.convert(sum, ty, ret).unwrap();
                drop(emitter);
                m.set_operand(m.instruction(ret).unwrap().operands()[0], sum)
                    .unwrap();
                let mut text = stable(&m);
                text.push_str("\ndefine i32 @main() {\nentry:\n");
                for seed in 0..32u64 {
                    let trips = seed % 7 + 1;
                    let inner_trips = seed % 5 + 1;
                    let (start, step, arguments, result_type) = if pointer {
                        (
                            4096u64,
                            16u64,
                            format!(
                                "ptr inttoptr (i64 4096 to ptr), i64 3, i8 {trips}, i8 {inner_trips}"
                            ),
                            "ptr",
                        )
                    } else {
                        let start = seed.wrapping_mul(0x9e3779b97f4a7c15);
                        let step = seed.wrapping_mul(997).wrapping_sub(1199);
                        (
                            start,
                            step,
                            format!("i64 {start}, i64 {step}, i8 {trips}, i8 {inner_trips}, i64 1"),
                            "i64",
                        )
                    };
                    let counter =
                        start.wrapping_add(step.wrapping_mul(trips - 1 + u64::from(post)));
                    let expected = offsets.iter().fold(0u64, |sum, &offset| {
                        sum.wrapping_add(counter.wrapping_add(offset as u64))
                    });
                    let expected = if pointer {
                        format!("inttoptr (i64 {expected} to ptr)")
                    } else {
                        expected.to_string()
                    };
                    text.push_str(&format!(" %r{seed} = call {result_type} @{name}({arguments})\n %ok{seed} = icmp eq {result_type} %r{seed}, {expected}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
                }
                text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
                llvm_check(&text, true);
            }
        }
    }
}

#[test]
fn enclosing_offset_sharing_preserves_distinct_initial_poison_dependencies() {
    let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll")).unwrap();
    let f = function(&m, "nested");
    let outer = block(&m, f, "outer");
    let inner = block(&m, f, "inner");
    let ret = terminator(&m, block(&m, f, "exit"));
    let layout = llvm_transform::x86_default_data_layout();
    let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
    let counter = analysis
        .describe(outer, value(&m, f, "i"))
        .unwrap()
        .unwrap();
    let extra = analysis
        .expressions_mut()
        .unknown(value(&m, f, "scale"))
        .unwrap()
        .unwrap();
    let dependent_start = analysis
        .expressions_mut()
        .add(&counter.start, &extra, 1)
        .unwrap();
    let dependent = analysis
        .expressions_mut()
        .recurrence(outer, &dependent_start, &counter.step)
        .unwrap();
    let independent = analysis
        .expressions_mut()
        .recurrence(outer, &counter.start, &counter.step)
        .unwrap();
    let expression = Expression {
        ty: Type::Integer(64),
        start: dependent,
        step: analysis.expressions_mut().constant(64, 0).unwrap(),
        base: None,
    };
    let independent = Expression {
        start: independent,
        ..expression.clone()
    };
    let inputs = ExpansionInputs::from_data(analysis.into_data());
    let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
    let poisoned = expander
        .expand(&expression, inner, ret, &ExpansionOptions::default())
        .unwrap();
    let defined = expander
        .expand(&independent, inner, ret, &ExpansionOptions::default())
        .unwrap();
    assert_ne!(poisoned, defined);
    assert_eq!(
        expander
            .inserted()
            .iter()
            .filter(|&&i| expander.module().instruction(i).unwrap().opcode == Opcode::Phi)
            .count(),
        2
    );
    drop(expander);
    m.set_operand(m.instruction(ret).unwrap().operands()[0], defined)
        .unwrap();
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\n %r = call i64 @nested(i64 17, i64 -3, i8 5, i8 2, i64 poison)\n %ok = icmp eq i64 %r, 5\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins reading an enclosing loop's counter with an offset, which Python does not do (`phi_for` reuses the exact phi or makes one); removed for Python parity"]
fn enclosing_symbolic_offsets_require_a_defined_invariant() {
    use llparse::llvm_transform::lsr_expand::InstructionEmitter;
    for pointer in [false, true] {
        let name = if pointer { "pointer_nested" } else { "nested" };
        let argument = if pointer { "start" } else { "scale" };
        for mode in ["unfrozen", "noundef", "frozen"] {
            let mut source = include_str!("../fixtures/lsr_expand_dag.ll").to_owned();
            if mode == "noundef" {
                source = source
                    .lines()
                    .map(|line| {
                        if line.starts_with("define ") {
                            line.replace(
                                &format!("i64 %{argument}"),
                                &format!("i64 noundef %{argument}"),
                            )
                        } else {
                            line.to_owned()
                        }
                    })
                    .collect::<Vec<_>>()
                    .join("\n")
                    + "\n";
            } else if mode == "frozen" {
                let prefix = if pointer {
                    "define ptr @pointer_nested(ptr %base, i64 %start, i8 %n, i8 %m) {\nentry:\n"
                } else {
                    "define i64 @nested(i64 %start, i64 %step, i8 %n, i8 %m, i64 %scale) {\nentry:\n"
                };
                source = source.replace(
                    prefix,
                    &format!("{prefix}  %safe = freeze i64 %{argument}\n"),
                );
            }
            for post in [false, true] {
                let mut m = llvm_parse::parse_module(&source).unwrap();
                let f = function(&m, name);
                let outer = block(&m, f, "outer");
                let inner = block(&m, f, "inner");
                let ret = terminator(&m, block(&m, f, "exit"));
                let layout = llvm_transform::x86_default_data_layout();
                let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
                let base = analysis
                    .describe(inner, value(&m, f, if pointer { "p" } else { "i" }))
                    .unwrap()
                    .unwrap();
                let offset = analysis
                    .expressions_mut()
                    .unknown(value(
                        &m,
                        f,
                        if mode == "frozen" { "safe" } else { argument },
                    ))
                    .unwrap()
                    .unwrap();
                let shifted = Expression {
                    start: analysis
                        .expressions_mut()
                        .add(&base.start, &offset, 1)
                        .unwrap(),
                    ..base.clone()
                };
                let inputs = ExpansionInputs::from_data(analysis.into_data());
                let mut expander = ExpressionExpander::new(&mut m, f, layout, &inputs).unwrap();
                let options = ExpansionOptions {
                    post_increment: if post {
                        HashSet::from_iter([outer])
                    } else {
                        HashSet::default()
                    },
                    ..Default::default()
                };
                let a = expander.expand(&base, inner, ret, &options).unwrap();
                let b = expander.expand(&shifted, inner, ret, &options).unwrap();
                let phis = expander
                    .inserted()
                    .iter()
                    .filter(|&&i| expander.module().instruction(i).unwrap().opcode == Opcode::Phi)
                    .count();
                assert_eq!(
                    phis,
                    if mode == "unfrozen" { 2 } else { 1 },
                    "{mode} post={post}\n{}",
                    stable(expander.module())
                );
                drop(expander);
                let ty = m.value(a).unwrap().ty.clone();
                let mut emitter = InstructionEmitter::new(&mut m, f, layout).unwrap();
                let a = emitter.convert(a, Type::Integer(64), ret).unwrap();
                let b = emitter.convert(b, Type::Integer(64), ret).unwrap();
                let sum = emitter.binary(Opcode::Add, a, b, ret).unwrap();
                let sum = emitter.convert(sum, ty, ret).unwrap();
                drop(emitter);
                m.set_operand(m.instruction(ret).unwrap().operands()[0], sum)
                    .unwrap();
                let mut text = stable(&m);
                text.push_str("\ndefine i32 @main() {\nentry:\n");
                for seed in 0..32u64 {
                    let start = seed.wrapping_mul(0x9e3779b97f4a7c15);
                    let step = seed.wrapping_mul(997).wrapping_sub(1199);
                    let scale = seed.wrapping_mul(0xd1b54a32d192ed03);
                    let trips = seed % 7 + 1;
                    let (args, result_type, expected) = if pointer {
                        let expected = 4096u64
                            .wrapping_add(16 * (trips - 1 + u64::from(post)))
                            .wrapping_mul(2)
                            .wrapping_add(start);
                        (
                            format!(
                                "ptr inttoptr (i64 4096 to ptr), i64 {start}, i8 {trips}, i8 2"
                            ),
                            "ptr",
                            format!("inttoptr (i64 {expected} to ptr)"),
                        )
                    } else {
                        let expected = start
                            .wrapping_add(step.wrapping_mul(trips - 1 + u64::from(post)))
                            .wrapping_mul(2)
                            .wrapping_add(scale);
                        (
                            format!("i64 {start}, i64 {step}, i8 {trips}, i8 2, i64 {scale}"),
                            "i64",
                            expected.to_string(),
                        )
                    };
                    text.push_str(&format!(" %r{seed} = call {result_type} @{name}({args})\n %ok{seed} = icmp eq {result_type} %r{seed}, {expected}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
                }
                text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
                llvm_check(&text, true);
            }
        }
    }
}

#[test]
fn a_failed_root_removes_completed_children_and_preserves_previous_expansions() {
    let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll")).unwrap();
    let f = function(&m, "nested");
    let header = block(&m, f, "inner");
    let ret = terminator(&m, block(&m, f, "exit"));
    let at = m
        .block(header)
        .unwrap()
        .instructions()
        .iter()
        .copied()
        .find(|&i| m.instruction(i).unwrap().opcode != Opcode::Phi)
        .unwrap();
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let inner = analysis
        .describe(header, value(&m, f, "j"))
        .unwrap()
        .unwrap();
    let outer_header = block(&m, f, "outer");
    let original_outer = analysis
        .describe(outer_header, value(&m, f, "i"))
        .unwrap()
        .unwrap();
    let seven = analysis.expressions_mut().constant(64, 7).unwrap();
    let shifted_start = analysis
        .expressions_mut()
        .add(&original_outer.start, &seven, 1)
        .unwrap();
    // A constant offset alone can now share the source. Change its stride
    // too, so the failed root still has a newly emitted counter to roll back.
    let shifted_step = analysis
        .expressions_mut()
        .scale(&original_outer.step, 2)
        .unwrap();
    let shifted = analysis
        .expressions_mut()
        .recurrence(outer_header, &shifted_start, &shifted_step)
        .unwrap();
    let outer = Expression {
        ty: Type::Integer(64),
        start: shifted,
        step: analysis.expressions_mut().constant(64, 0).unwrap(),
        base: None,
    };
    let local = analysis
        .expressions_mut()
        .unknown(value(&m, f, "answer"))
        .unwrap()
        .unwrap();
    let start = analysis
        .expressions_mut()
        .add(&outer.start, &local, 1)
        .unwrap();
    let bad = Expression {
        start,
        ..outer.clone()
    };
    let varying_step = analysis
        .expressions_mut()
        .unknown(value(&m, f, "j"))
        .unwrap()
        .unwrap();
    let invalid_counter = Expression {
        step: varying_step,
        ..inner.clone()
    };
    let data = ExpansionInputs::capture(analysis).unwrap();
    let mut e =
        ExpressionExpander::new(&mut m, f, llvm_transform::x86_default_data_layout(), &data)
            .unwrap();
    let kept = e
        .expand(&inner, header, ret, &ExpansionOptions::default())
        .unwrap();
    assert!(
        matches!(e.expand(&invalid_counter,header,ret,&ExpansionOptions::default()),
        Err(ExpansionError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::VariantRecurrence(h))) if h==header)
    );
    let before = stable(e.module());
    let count = e.inserted().len();
    assert!(matches!(
        e.expand(&bad, header, at, &ExpansionOptions::default()),
        Err(ExpansionError::UnavailableValue { .. })
    ));
    assert_eq!(e.inserted().len(), count);
    assert_eq!(stable(e.module()), before);
    assert_eq!(
        e.expand(&inner, header, ret, &ExpansionOptions::default())
            .unwrap(),
        kept
    );
    e.expand(&outer, header, ret, &ExpansionOptions::default())
        .unwrap();
    assert!(
        e.inserted()
            .iter()
            .any(|&i| e.module().instruction(i).unwrap().opcode == Opcode::Phi)
    );
    stable(e.module());
}

#[test]
fn deeply_nested_expression_projection_emission_and_drop_do_not_recurse() {
    use llparse::llvm_analysis::recurrence::RecurrenceExpressions;
    let mut m=llvm_parse::parse_module("define i64 @f(i64 %a, i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret i64 %a\n}").unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let ret = terminator(&m, block(&m, f, "exit"));
    let mut context = RecurrenceExpressions::new(&m, llvm_transform::x86_default_data_layout());
    let mut start = context.unknown(value(&m, f, "a")).unwrap().unwrap();
    for _ in 0..8192 {
        start = context.unsigned_divide(&start, 3).unwrap().unwrap();
    }
    let expression = Expression {
        ty: Type::Integer(64),
        start,
        step: context.constant(64, 0).unwrap(),
        base: None,
    };
    let data = ExpansionInputs::from_data(context.into_data());
    let mut e =
        ExpressionExpander::new(&mut m, f, llvm_transform::x86_default_data_layout(), &data)
            .unwrap();
    e.expand(&expression, header, ret, &ExpansionOptions::default())
        .unwrap();
    assert_eq!(e.inserted().len(), 8192);
    e.module().verify().unwrap();
}

#[test]
fn expands_strict_descriptions_across_the_candidate_fixture_inventory() {
    let files: std::collections::BTreeSet<_> =
        include_str!("../fixtures/python_lsr_candidates.tsv")
            .lines()
            .map(|l| l.split('\t').next().unwrap())
            .collect();
    let mut total = 0;
    for file in files {
        let mut m = llvm_parse::parse_module(
            std::fs::read_to_string(format!(
                "{}/tests/fixtures/{file}",
                env!("CARGO_MANIFEST_DIR")
            ))
            .unwrap(),
        )
        .unwrap();
        let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
            &m,
            llvm_transform::x86_default_data_layout(),
        );
        llvm_transform::lower_scalar_geps_in_module(&mut m, &layout).unwrap();
        let functions: Vec<_> = m
            .functions()
            .filter(|(_, f)| !f.declaration)
            .map(|(f, _)| f)
            .collect();
        for f in functions {
            let headers: Vec<_> = m
                .loop_info(f)
                .unwrap()
                .loops()
                .iter()
                .map(|l| l.header())
                .collect();
            for header in headers {
                assert!(
                    llvm_transform::simplify_loop(&mut m, header)
                        .unwrap()
                        .is_some()
                );
            }
            let points: Vec<_> = m
                .function(f)
                .unwrap()
                .blocks()
                .iter()
                .flat_map(|&b| {
                    let instructions = m.block(b).unwrap().instructions();
                    let first = instructions
                        .iter()
                        .copied()
                        .find(|&i| m.instruction(i).unwrap().opcode != Opcode::Phi)
                        .unwrap();
                    instructions
                        .iter()
                        .enumerate()
                        .filter_map(|(index, &i)| {
                            let instruction = m.instruction(i).unwrap();
                            let value = instruction.result?;
                            let before = if instruction.opcode == Opcode::Phi {
                                first
                            } else {
                                *instructions.get(index + 1)?
                            };
                            Some((value, before))
                        })
                        .collect::<Vec<_>>()
                })
                .collect();
            let mut analysis = LoopRecurrences::new(&m, f, &layout).unwrap();
            let headers: Vec<_> = analysis
                .loop_info()
                .loops()
                .iter()
                .map(|l| l.header())
                .collect();
            let mut roots = Vec::new();
            for header in headers {
                for &(value, before) in &points {
                    if let Some(expression) = analysis.describe(header, value).unwrap() {
                        roots.push((header, before, expression));
                    }
                }
            }
            let data = ExpansionInputs::capture(analysis).unwrap();
            let mut e = ExpressionExpander::new(&mut m, f, &layout, &data).unwrap();
            for (header, before, expression) in roots {
                e.expand(&expression,header,before,&ExpansionOptions::default()).unwrap_or_else(|error|panic!("{file}, header {header:?}, before {before:?}, expression {expression:?}: {error}"));
                total += 1;
            }
            e.module()
                .verify()
                .unwrap_or_else(|error| panic!("{file}: {error}"));
        }
        llvm_check(&stable(&m), false);
    }
    // The complement of an `i1` is described, as in Python since 36fb63d6.
    assert_eq!(total, 312);
    eprintln!("expanded {total} strict descriptions");
}

#[test]
fn validates_ownership_and_pointer_widths_and_caches_unbased_pointer_casts() {
    use llparse::llvm_analysis::recurrence::{RecurrenceError, RecurrenceExpressions};
    let mut m=llvm_parse::parse_module("target datalayout = \"e-p:64:64-p1:64:64:64:32-p2:32:32-p3:64:64-ni:3\"\ndefine void @f(ptr addrspace(1) %index32, ptr addrspace(2) %pointer32, ptr addrspace(3) %nonintegral, i32 %offset, i1 %again) {\nentry:\n br label %loop\nloop:\n br i1 %again, label %loop, label %exit\nexit:\n ret void\n}").unwrap();
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_transform::x86_default_data_layout(),
    );
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let ret = terminator(&m, block(&m, f, "exit"));
    let base = value(&m, f, "index32");
    let mut context = RecurrenceExpressions::new(&m, &layout);
    let zero = context.constant(64, 0).unwrap();
    let one = context.constant(64, 1).unwrap();
    let pointer = Expression {
        ty: Type::Pointer { address_space: 1 },
        base: Some(base),
        start: zero.clone(),
        step: zero.clone(),
    };
    let changing = Expression {
        step: one,
        ..pointer.clone()
    };
    let offset = context.unknown(value(&m, f, "offset")).unwrap().unwrap();
    let unbased = Expression {
        ty: Type::Pointer { address_space: 2 },
        base: None,
        start: offset,
        step: context.constant(32, 0).unwrap(),
    };
    let nonintegral = Expression {
        ty: Type::Pointer { address_space: 3 },
        base: Some(value(&m, f, "nonintegral")),
        start: context.constant(64, 3).unwrap(),
        step: zero.clone(),
    };
    let null = Expression {
        base: None,
        start: zero.clone(),
        step: zero.clone(),
        ..nonintegral.clone()
    };
    let pointer32 = context.unknown(value(&m, f, "pointer32")).unwrap().unwrap();
    let narrowed = Expression {
        ty: Type::Integer(16),
        base: None,
        start: context.truncate(&pointer32, 16).unwrap(),
        step: context.constant(16, 0).unwrap(),
    };
    let raw_nonintegral = context
        .unknown(value(&m, f, "nonintegral"))
        .unwrap()
        .unwrap();
    let bad_cast = Expression {
        ty: Type::Integer(16),
        base: None,
        start: context.truncate(&raw_nonintegral, 16).unwrap(),
        step: context.constant(16, 0).unwrap(),
    };
    let other = RecurrenceExpressions::new(&m, &layout);
    let foreign = ExpansionInputs::from_data(other.into_data());
    let data = ExpansionInputs::from_data(context.into_data());
    let mut e = ExpressionExpander::new(&mut m, f, &layout, &foreign).unwrap();
    assert!(matches!(
        e.expand(&pointer, header, ret, &ExpansionOptions::default()),
        Err(ExpansionError::Recurrence(
            RecurrenceError::ForeignExpression
        ))
    ));
    assert!(e.inserted().is_empty());
    drop(e);
    let mut e = ExpressionExpander::new(&mut m, f, &layout, &data).unwrap();
    assert_eq!(
        e.expand(&pointer, header, ret, &ExpansionOptions::default())
            .unwrap(),
        base
    );
    assert!(matches!(
        e.expand(&changing, header, ret, &ExpansionOptions::default()),
        Err(ExpansionError::PointerIndexWidth {
            pointer_bits: 64,
            index_bits: 32,
            ..
        })
    ));
    assert!(e.inserted().is_empty());
    let bad_position = ExpansionOptions {
        increment_positions: llparse::hash::HashMap::from_iter([(header, ret)]),
        ..Default::default()
    };
    assert!(matches!(
        e.expand(&pointer, header, ret, &bad_position),
        Err(ExpansionError::InvalidAnchor(_))
    ));
    assert!(e.inserted().is_empty());
    let cast = e
        .expand(&unbased, header, ret, &ExpansionOptions::default())
        .unwrap();
    let count = e.inserted().len();
    assert_eq!(
        e.expand(&unbased, header, ret, &ExpansionOptions::default())
            .unwrap(),
        cast
    );
    assert_eq!(e.inserted().len(), count);
    e.expand(&nonintegral, header, ret, &ExpansionOptions::default())
        .unwrap();
    e.expand(&null, header, ret, &ExpansionOptions::default())
        .unwrap();
    e.expand(&narrowed, header, ret, &ExpansionOptions::default())
        .unwrap();
    let before = stable(e.module());
    let count = e.inserted().len();
    assert!(matches!(
        e.expand(&bad_cast, header, ret, &ExpansionOptions::default()),
        Err(ExpansionError::NonIntegralPointer(_))
    ));
    assert_eq!(e.inserted().len(), count);
    assert_eq!(stable(e.module()), before);
    let text = stable(e.module());
    assert!(text.contains("getelementptr i8, ptr addrspace(3)"));
    assert!(text.contains("ptrtoint ptr addrspace(2) %pointer32 to i32"));
    assert!(text.contains("trunc i32"));
    llvm_check(&text, false);
}

#[test]
#[ignore = "Pins a poison-safety check on counter reuse that Python lacks; removed for Python parity"]
fn reuses_only_plain_matching_counters_and_prefers_the_first_equivalent_phi() {
    for (name, reused) in [
        ("plain_add", true),
        ("plain_sub", true),
        ("pointer", true),
        ("chain8", true),
        ("chain9", false),
        ("commuted", false),
        ("inside_step", false),
        ("flagged_update", false),
        ("flagged_start", false),
        ("flagged_step", false),
        ("opaque_step", true),
        ("inbounds", false),
        ("duplicates", true),
        ("harmless_metadata", true),
        ("call_attributes", true),
        ("range_call", false),
    ] {
        let mut m =
            llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_reuse.ll")).unwrap();
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        let ret = terminator(&m, block(&m, f, "exit"));
        let iv = value(&m, f, "iv");
        let source = if name == "duplicates" {
            value(&m, f, "other")
        } else {
            iv
        };
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let expression = analysis.describe(header, source).unwrap().unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        if name == "plain_add" {
            let other = function(&m, "plain_sub");
            let before = stable(&m);
            assert!(matches!(
                ExpressionExpander::new(
                    &mut m,
                    other,
                    llvm_transform::x86_default_data_layout(),
                    &inputs
                ),
                Err(ExpansionError::Ir(llparse::llvm_ir::IrError::CrossFunction))
            ));
            assert_eq!(stable(&m), before);
        }
        let mut e = ExpressionExpander::new(
            &mut m,
            f,
            llvm_transform::x86_default_data_layout(),
            &inputs,
        )
        .unwrap();
        let replacement = e
            .expand(&expression, header, ret, &ExpansionOptions::default())
            .unwrap();
        assert_eq!(replacement == iv, reused, "{name}");
        if reused {
            assert!(e.inserted().is_empty(), "{name}");
        } else {
            assert!(
                e.inserted()
                    .iter()
                    .any(|&i| e.module().instruction(i).unwrap().opcode == Opcode::Phi),
                "{name}"
            );
        }
        let text = stable(e.module());
        llvm_check(&text, false);
    }
}

#[test]
fn reused_counter_post_reads_take_the_whole_chain_or_expand_one_early_step() {
    for name in ["plain_add", "plain_sub", "pointer", "chain8"] {
        let mut m =
            llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_reuse.ll")).unwrap();
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        let at = *m
            .block(header)
            .unwrap()
            .instructions()
            .iter()
            .find(|&&i| m.instruction(i).unwrap().opcode != Opcode::Phi)
            .unwrap();
        let ret = terminator(&m, block(&m, f, "exit"));
        let increment = value(&m, f, "next");
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let expression = analysis
            .describe(header, value(&m, f, "iv"))
            .unwrap()
            .unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        let mut e = ExpressionExpander::new(
            &mut m,
            f,
            llvm_transform::x86_default_data_layout(),
            &inputs,
        )
        .unwrap();
        let options = ExpansionOptions {
            post_increment: HashSet::from_iter([header]),
            ..Default::default()
        };
        assert_eq!(
            e.expand(&expression, header, ret, &options).unwrap(),
            increment,
            "{name}"
        );
        assert!(e.inserted().is_empty());
        let early = e.expand(&expression, header, at, &options).unwrap();
        assert_ne!(early, increment);
        assert!(
            e.inserted()
                .iter()
                .all(|&i| e.module().instruction(i).unwrap().opcode != Opcode::Phi)
        );
        let count = e.inserted().len();
        assert_eq!(e.expand(&expression, header, at, &options).unwrap(), early);
        assert_eq!(e.inserted().len(), count);
        llvm_check(&stable(e.module()), false);
    }
}

#[test]
fn flagged_unused_phi_cannot_poison_a_new_wrapping_counter() {
    let mut m = llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_reuse.ll")).unwrap();
    let f = function(&m, "poison_counter");
    let header = block(&m, f, "loop");
    let ret = terminator(&m, block(&m, f, "exit"));
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    // This requested counter is plain i8 modular arithmetic. It does not carry
    // the unrelated source PHI's nsw promise, even though its algebra matches.
    let start = analysis.expressions_mut().constant(8, 127).unwrap();
    let step = analysis.expressions_mut().constant(8, 1).unwrap();
    let expression = Expression {
        ty: Type::Integer(8),
        start,
        step,
        base: None,
    };
    let iv = value(&m, f, "iv");
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let mut e = ExpressionExpander::new(
        &mut m,
        f,
        llvm_transform::x86_default_data_layout(),
        &inputs,
    )
    .unwrap();
    let replacement = e
        .expand(&expression, header, ret, &ExpansionOptions::default())
        .unwrap();
    assert_ne!(replacement, iv);
    drop(e);
    m.set_operand(m.instruction(ret).unwrap().operands()[0], replacement)
        .unwrap();
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n %result = call i8 @poison_counter()\n %ok = icmp eq i8 %result, -128\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn an_outer_post_increment_changes_an_inner_counters_start_and_prevents_reuse() {
    for post_inner in [false, true] {
        let mut m =
            llvm_parse::parse_module(include_str!("../fixtures/lsr_expand_dag.ll")).unwrap();
        let f = function(&m, "pointer_nested");
        let outer = block(&m, f, "outer");
        let inner = block(&m, f, "inner");
        let q = value(&m, f, "q");
        let ret = terminator(&m, block(&m, f, "exit"));
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let expression = analysis.describe(inner, q).unwrap().unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        let mut e = ExpressionExpander::new(
            &mut m,
            f,
            llvm_transform::x86_default_data_layout(),
            &inputs,
        )
        .unwrap();
        assert_eq!(
            e.expand(&expression, inner, ret, &ExpansionOptions::default())
                .unwrap(),
            q
        );
        assert!(e.inserted().is_empty());
        let mut options = ExpansionOptions {
            post_increment: HashSet::from_iter([outer]),
            ..Default::default()
        };
        if post_inner {
            options.post_increment.insert(inner);
        }
        let replacement = e.expand(&expression, inner, ret, &options).unwrap();
        assert_ne!(replacement, q);
        assert!(
            e.inserted()
                .iter()
                .any(|&i| e.module().instruction(i).unwrap().opcode == Opcode::Phi)
        );
        drop(e);
        m.set_operand(m.instruction(ret).unwrap().operands()[0], replacement)
            .unwrap();
        let mut text = stable(&m);
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        for seed in 0..32 {
            let n = seed % 7 + 1;
            let inner = seed % 5 + 1;
            let expected = 4096 + 16 * n + 8 * (inner - 1 + i32::from(post_inner));
            text.push_str(&format!(" %r{seed} = call ptr @pointer_nested(ptr inttoptr (i64 4096 to ptr), i64 0, i8 {n}, i8 {inner})\n %ok{seed} = icmp eq ptr %r{seed}, inttoptr (i64 {expected} to ptr)\n"));
            if seed == 0 {
                text.push_str(" %all0 = and i1 true, %ok0\n");
            } else {
                text.push_str(&format!(
                    " %all{seed} = and i1 %all{}, %ok{seed}\n",
                    seed - 1
                ));
            }
        }
        text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins a poison-safety check on counter reuse that Python lacks; removed for Python parity"]
fn cancelled_poison_strides_do_not_taint_initial_or_post_increment_reads() {
    for name in ["simple", "factored"] {
        for post in [false, true] {
            let mut m =
                llvm_parse::parse_module(include_str!("../fixtures/lsr_poison_stride.ll")).unwrap();
            let f = function(&m, name);
            let header = block(&m, f, "loop");
            let ret = terminator(&m, block(&m, f, "exit"));
            let iv = value(&m, f, "iv");
            let mut analysis =
                LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
            let mut expression = analysis.describe(header, iv).unwrap().unwrap();
            let mut options = ExpansionOptions::default();
            if post {
                expression.start = analysis
                    .expressions_mut()
                    .add(&expression.start, &expression.step, -1)
                    .unwrap();
                options.post_increment.insert(header);
            }
            let inputs = ExpansionInputs::capture(analysis).unwrap();
            let mut expander = ExpressionExpander::new(
                &mut m,
                f,
                llvm_transform::x86_default_data_layout(),
                &inputs,
            )
            .unwrap();
            let replacement = expander.expand(&expression, header, ret, &options).unwrap();
            // Both source counters before iv have the same modular algebra,
            // but poison b/step makes their initial value poison. iv is defined.
            assert_eq!(replacement, iv, "{name}, post={post}");
            assert!(expander.inserted().is_empty());
            llvm_check(&stable(expander.module()), false);
        }
    }
}
