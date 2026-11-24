use llparse::llvm_analysis::{
    lsr_fixups::{Fixup, FixupGroup},
    lsr_formula::{Formula, ScaledRegister},
    lsr_policy::X86StrengthReductionPolicy,
    lsr_uses::UseKind,
    recurrence::{Expression, LoopRecurrences},
};
use llparse::llvm_ir::{
    BlockId, FunctionId, InstructionId, Module, Opcode, Type, ValueId, ValueKind,
};
use llparse::llvm_passes::{
    self,
    lsr_expand::{ApplicationPlan, ExpansionInputs, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};
use std::collections::HashMap;
#[path = "../examples/support/apply_formulas.rs"]
mod apply_formulas;
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn block(m: &Module, f: FunctionId, name: &str) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name(m.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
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
        .find(|&v| m.name(v).unwrap() == Some(name))
        .unwrap()
}
fn instruction(m: &Module, v: ValueId) -> InstructionId {
    let ValueKind::Instruction(i) = m.value(v).unwrap().kind else {
        panic!()
    };
    i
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
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-application-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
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
        let result = std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
            .arg(&path)
            .output()
            .unwrap();
        assert!(
            result.status.success(),
            "exit {:?}: {}",
            result.status.code(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}
fn single_group(
    m: &Module,
    user: InstructionId,
    slot: llparse::llvm_ir::OperandId,
    expression: Expression,
    kind: UseKind,
    offset: i64,
) -> FixupGroup {
    FixupGroup {
        expression,
        kind,
        access: None,
        fixups: vec![Fixup {
            user,
            slot,
            operand: m.operand(slot).unwrap().value.unwrap(),
            post_increment: false,
            offset,
            fully_outside_loop: false,
        }],
        min_offset: offset,
        max_offset: offset,
        all_fixups_outside_loop: false,
    }
}
#[test]
fn applies_initial_formulas_to_complete_loops_and_executes_like_originals() {
    let source = include_str!("fixtures/lsr_expand_dag.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let mut changed = 0;
    for (name, header) in [
        ("affine", "loop"),
        ("complex", "loop"),
        ("address", "loop"),
        ("nested", "inner"),
        ("pointer_nested", "inner"),
    ] {
        let f = function(&m, name);
        let header = block(&m, f, header);
        let report = apply_formulas::apply(
            &mut m,
            f,
            header,
            llvm_passes::x86_default_data_layout(),
            &HashMap::new(),
        )
        .unwrap_or_else(|e| panic!("{name}: {e}"));
        changed += report.rewritten_slots;
        m.verify().unwrap();
    }
    assert!(changed > 0);
    let mut original = source
        .lines()
        .filter(|line| !line.starts_with("declare "))
        .collect::<Vec<_>>()
        .join("\n");
    for name in ["affine", "complex", "address", "nested", "pointer_nested"] {
        original = original.replace(&format!("@{name}("), &format!("@original_{name}("));
    }
    let mut text = stable(&m);
    text.push_str(&original);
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
            text.push_str(&format!(" %old{check} = call {ty} @original_{name}({args})\n %new{check} = call {ty} @{name}({args})\n %ok{check} = icmp eq {ty} %old{check}, %new{check}\n"));
            if check == 0 {
                text.push_str(" %all0 = and i1 true, %ok0\n");
            } else {
                text.push_str(&format!(
                    " %all{check} = and i1 %all{}, %ok{check}\n",
                    check - 1
                ));
            }
            check += 1;
        }
    }
    text.push_str(&format!(
        " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
        check - 1
    ));
    llvm_check(&text, true);
}
#[test]
fn exact_slots_keep_stored_pointer_values_and_addresses_independent() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_fixups.ll")).unwrap();
    let f = function(&m, "offsets");
    let header = block(&m, f, "loop");
    let store = *m
        .block(header)
        .unwrap()
        .instructions()
        .iter()
        .find(|&&i| m.instruction(i).unwrap().opcode == Opcode::Store)
        .unwrap();
    let slots = m.instruction(store).unwrap().operands().to_vec();
    assert_eq!(
        m.operand(slots[0]).unwrap().value,
        m.operand(slots[1]).unwrap().value
    );
    let report = apply_formulas::apply(
        &mut m,
        f,
        header,
        llvm_passes::x86_default_data_layout(),
        &HashMap::new(),
    )
    .unwrap();
    assert!(report.rewritten_slots > 0);
    assert_ne!(
        m.operand(slots[0]).unwrap().value,
        m.operand(slots[1]).unwrap().value
    );
    llvm_check(&stable(&m), false);
}
#[test]
fn negative_scaled_compare_accounts_for_both_immediate_offsets() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_apply.ll")).unwrap();
    let f = function(&m, "compare");
    let header = block(&m, f, "loop");
    let compare = instruction(&m, value(&m, f, "test"));
    let slot = m.instruction(compare).unwrap().operands()[0];
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let iv = analysis
        .describe(header, value(&m, f, "iv"))
        .unwrap()
        .unwrap();
    let expression = llparse::llvm_analysis::lsr_registers::Registers::new(&mut analysis, header)
        .unwrap()
        .multiply(&iv, -1)
        .unwrap()
        .unwrap();
    let group = single_group(&m, compare, slot, expression, UseKind::IcmpZero, 42);
    let formula = Formula {
        base_offset: -5,
        unfolded_offset: 5,
        scaled: Some(ScaledRegister {
            scale: std::num::NonZeroI64::new(-1).unwrap(),
            register: iv,
        }),
        ..Default::default()
    };
    let plan = ApplicationPlan::prepare(
        &mut analysis,
        header,
        &[(group, formula)],
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    ExpressionExpander::new(&mut m, f, llvm_passes::x86_default_data_layout(), &inputs)
        .unwrap()
        .apply(&plan)
        .unwrap();
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n %a = call i1 @compare(i8 32)\n %b = call i1 @compare(i8 42)\n %not_a = xor i1 %a, true\n %ok = and i1 %not_a, %b\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}
#[test]
fn failure_after_a_completed_fixup_restores_source_slots_and_erases_new_cycles() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_expand_dag.ll")).unwrap();
    let f = function(&m, "affine");
    let header = block(&m, f, "loop");
    let ret = *m
        .block(block(&m, f, "exit"))
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    let ret_slot = m.instruction(ret).unwrap().operands()[0];
    let first = instruction(&m, value(&m, f, "scaled"));
    let first_slot = m.instruction(first).unwrap().operands()[0];
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let answer = analysis
        .describe(header, value(&m, f, "answer"))
        .unwrap()
        .unwrap();
    let shifted_answer =
        llparse::llvm_analysis::lsr_registers::Registers::new(&mut analysis, header)
            .unwrap()
            .add_constant(&answer, 1)
            .unwrap();
    let good = single_group(&m, ret, ret_slot, answer.clone(), UseKind::Basic, 0);
    let opaque = analysis
        .expressions_mut()
        .unknown(value(&m, f, "answer"))
        .unwrap()
        .unwrap();
    let bad_register = Expression {
        ty: Type::Integer(64),
        start: opaque,
        step: analysis.expressions_mut().constant(64, 0).unwrap(),
        base: None,
    };
    let bad = single_group(
        &m,
        first,
        first_slot,
        bad_register.clone(),
        UseKind::Basic,
        0,
    );
    let plan = ApplicationPlan::prepare(
        &mut analysis,
        header,
        &[
            (
                good,
                Formula {
                    base_regs: vec![shifted_answer],
                    unfolded_offset: -1,
                    ..Default::default()
                },
            ),
            (
                bad,
                Formula {
                    base_regs: vec![bad_register],
                    ..Default::default()
                },
            ),
        ],
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let before = stable(&m);
    assert!(
        ExpressionExpander::new(&mut m, f, llvm_passes::x86_default_data_layout(), &inputs)
            .unwrap()
            .apply(&plan)
            .is_err()
    );
    assert_eq!(stable(&m), before);
}

#[test]
fn integerizes_pointer_compares_and_materializes_phi_values_on_incoming_edges() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/lsr_apply.ll")).unwrap();
    for name in ["pointer_compare", "phi_edges"] {
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        apply_formulas::apply(
            &mut m,
            f,
            header,
            llvm_passes::x86_default_data_layout(),
            &HashMap::new(),
        )
        .unwrap_or_else(|e| panic!("{name}: {e}"));
    }
    let f = function(&m, "pointer_compare");
    let compare = instruction(&m, value(&m, f, "test"));
    let operand = m.instruction(compare).unwrap().operands()[0];
    assert_eq!(
        m.value(m.operand(operand).unwrap().value.unwrap())
            .unwrap()
            .ty,
        Type::Integer(64)
    );
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    let mut check = 0;
    for n in 1..=80 {
        let expected = n == 65;
        text.push_str(&format!(" %p{check} = call i1 @pointer_compare(ptr inttoptr (i64 4096 to ptr), i8 {n})\n %ok{check} = icmp eq i1 %p{check}, {expected}\n"));
        if check == 0 {
            text.push_str(" %all0 = and i1 true, %ok0\n");
        } else {
            text.push_str(&format!(
                " %all{check} = and i1 %all{}, %ok{check}\n",
                check - 1
            ));
        }
        check += 1;
        for choose in [true, false] {
            let start = (n * 97 - 350) as i64;
            let step = (n - 37) as i64;
            let iv = start + step * (n as i64 - 1);
            let expected = if choose { iv * 4 } else { iv + 7 };
            text.push_str(&format!(" %p{check} = call i64 @phi_edges(i64 {start}, i64 {step}, i8 {n}, i1 {choose})\n %ok{check} = icmp eq i64 %p{check}, {expected}\n %all{check} = and i1 %all{}, %ok{check}\n",check-1));
            check += 1;
        }
    }
    text.push_str(&format!(
        " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
        check - 1
    ));
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn explicit_symbols_use_integer_offset_counters_and_load_the_same_bytes() {
    use llparse::llvm_analysis::{
        iv_users::collect_counter_uses,
        lsr_candidates::{CandidateInputs, CandidatePlan},
        lsr_fixups::group_fixups,
        lsr_uses::classify_counter_uses,
    };
    let bytes = (0..256).map(|n| format!("\\{n:02X}")).collect::<String>();
    let source = format!(
        "@data = internal global [256 x i8] c\"{bytes}\"\ndefine i8 @f(i8 %n) {{\nentry:\n br label %loop\nloop:\n %iv = phi i64 [ 0, %entry ], [ %next, %loop ]\n %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]\n %scaled = mul i64 %iv, 3\n %address = getelementptr i8, ptr @data, i64 %scaled\n %loaded = load i8, ptr %address\n %next = add i64 %iv, 1\n %index_next = add i8 %index, 1\n %again = icmp ult i8 %index_next, %n\n br i1 %again, label %loop, label %exit\nexit:\n ret i8 %loaded\n}}"
    );
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let policy = X86StrengthReductionPolicy::default();
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses).unwrap();
    let mut candidates = CandidatePlan::new(&mut analysis, &groups, inputs, &policy).unwrap();
    while candidates
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    let mut symbols = 0;
    let selected = candidates
        .uses()
        .iter()
        .map(|use_| {
            let formula = use_
                .formulas()
                .iter()
                .find(|f| f.base_global.is_some())
                .unwrap_or(&use_.formulas()[0]);
            symbols += usize::from(formula.base_global.is_some());
            (use_.group.clone(), formula.clone())
        })
        .collect::<Vec<_>>();
    assert!(symbols > 0);
    let plan = ApplicationPlan::prepare(&mut analysis, header, &selected, &policy).unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let report =
        ExpressionExpander::new(&mut m, f, llvm_passes::x86_default_data_layout(), &inputs)
            .unwrap()
            .apply(&plan)
            .unwrap();
    assert!(report.inserted.iter().all(|&i| {
        m.instruction(i).unwrap().opcode != Opcode::Phi
            || m.value(m.instruction(i).unwrap().result.unwrap())
                .unwrap()
                .ty
                == Type::Integer(64)
            || m.value(m.instruction(i).unwrap().result.unwrap())
                .unwrap()
                .ty
                == Type::Integer(8)
    }));
    assert!(report.inserted.iter().any(|&i| {
        m.instruction(i).unwrap().opcode == Opcode::Phi
            && m.value(m.instruction(i).unwrap().result.unwrap())
                .unwrap()
                .ty
                == Type::Integer(64)
    }));
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    for n in 1..=64 {
        let expected = (n - 1) * 3;
        let i = n - 1;
        text.push_str(&format!(
            " %r{i} = call i8 @f(i8 {n})\n %ok{i} = icmp eq i8 %r{i}, {expected}\n"
        ));
        if i == 0 {
            text.push_str(" %all0 = and i1 true, %ok0\n");
        } else {
            text.push_str(&format!(" %all{i} = and i1 %all{}, %ok{i}\n", i - 1));
        }
    }
    text.push_str(" %status = select i1 %all63, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn widened_register_formulas_truncate_at_the_source_operand_width() {
    use llparse::llvm_analysis::{
        iv_users::collect_counter_uses,
        lsr_candidates::{CandidateInputs, CandidatePlan},
        lsr_fixups::group_fixups,
        lsr_uses::classify_counter_uses,
    };
    let source = "define i64 @f(i8 %start, i8 %n, i1 %choose) {\nentry:\n %wide_start = zext i8 %start to i64\n br label %loop\nloop:\n %narrow = phi i8 [ %start, %entry ], [ %narrow_next, %loop ]\n %wide = phi i64 [ %wide_start, %entry ], [ %wide_next, %loop ]\n %index = phi i8 [ 0, %entry ], [ %index_next, %loop ]\n %truncated = trunc i64 %wide to i8\n %picked = select i1 %choose, i8 %narrow, i8 %truncated\n %picked64 = zext i8 %picked to i64\n %large = mul i64 %wide, 4\n %answer = xor i64 %large, %picked64\n %wide_seen = xor i64 %wide, %answer\n %wrapped = icmp ult i8 %narrow, %start\n %wrapped64 = zext i1 %wrapped to i64\n %result = add i64 %wide_seen, %wrapped64\n %narrow_next = add i8 %narrow, 1\n %wide_next = add i64 %wide, 1\n %index_next = add i8 %index, 1\n %again = icmp ult i8 %index_next, %n\n br i1 %again, label %loop, label %exit\nexit:\n ret i64 %result\n}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let policy = X86StrengthReductionPolicy::default();
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let raw = collect_counter_uses(&mut analysis, header).unwrap();
    let uses = classify_counter_uses(&mut analysis, header, &raw.uses).unwrap();
    let groups = group_fixups(&mut analysis, header, &uses, &policy).unwrap();
    let inputs = CandidateInputs::collect(&mut analysis, header, &uses).unwrap();
    let mut candidates = CandidatePlan::new(&mut analysis, &groups, inputs, &policy).unwrap();
    while candidates
        .generate_next(&mut analysis, &policy)
        .unwrap()
        .is_some()
    {}
    let mut widened = 0;
    let selected = candidates
        .uses()
        .iter()
        .map(|use_| {
            let formula = use_
                .formulas()
                .iter()
                .find(|f| {
                    f.registers()
                        .any(|r| r.start.bits() > use_.group.expression.start.bits())
                })
                .unwrap_or(&use_.formulas()[0]);
            widened += usize::from(
                formula
                    .registers()
                    .any(|r| r.start.bits() > use_.group.expression.start.bits()),
            );
            (use_.group.clone(), formula.clone())
        })
        .collect::<Vec<_>>();
    assert!(widened > 0);
    let plan = ApplicationPlan::prepare(&mut analysis, header, &selected, &policy).unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    ExpressionExpander::new(&mut m, f, llvm_passes::x86_default_data_layout(), &inputs)
        .unwrap()
        .apply(&plan)
        .unwrap();
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\nentry:\n");
    for seed in 0..64 {
        let start = 250 + seed % 6;
        let n = seed % 7 + 1;
        let wide = start + n - 1;
        let expected = ((wide * 4) ^ (wide % 256) ^ wide) + i32::from(wide % 256 < start);
        text.push_str(&format!(" %r{seed} = call i64 @f(i8 {start}, i8 {n}, i1 {})\n %ok{seed} = icmp eq i64 %r{seed}, {expected}\n",seed%2==0));
        if seed == 0 {
            text.push_str(" %all0 = and i1 true, %ok0\n");
        } else {
            text.push_str(&format!(
                " %all{seed} = and i1 %all{}, %ok{seed}\n",
                seed - 1
            ));
        }
    }
    text.push_str(" %status = select i1 %all63, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn rejected_operand_contract_at_commit_removes_all_materialized_instructions() {
    let mut m=llvm_parse::parse_module("declare i32 @llvm.abs.i32(i32, i1 immarg)\ndefine i32 @f(i1 %again) {\nentry:\n br label %loop\nloop:\n %result = call i32 @llvm.abs.i32(i32 -5, i1 false)\n br i1 %again, label %loop, label %exit\nexit:\n ret i32 %result\n}").unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let call = instruction(&m, value(&m, f, "result"));
    let slot = m
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[1];
    let mut analysis = LoopRecurrences::new(&m, f, llvm_passes::x86_default_data_layout()).unwrap();
    let register = Expression {
        ty: Type::Integer(1),
        start: analysis.expressions_mut().constant(1, 0).unwrap(),
        step: analysis.expressions_mut().constant(1, 1).unwrap(),
        base: None,
    };
    let group = single_group(&m, call, slot, register.clone(), UseKind::Basic, 0);
    let formula = Formula {
        base_regs: vec![register],
        ..Default::default()
    };
    let plan = ApplicationPlan::prepare(
        &mut analysis,
        header,
        &[(group, formula)],
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap();
    let inputs = ExpansionInputs::capture(analysis).unwrap();
    let before = stable(&m);
    assert!(
        ExpressionExpander::new(&mut m, f, llvm_passes::x86_default_data_layout(), &inputs)
            .unwrap()
            .apply(&plan)
            .is_err()
    );
    assert_eq!(stable(&m), before);
    llvm_check(&before, false);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn exact_source_reuse_keeps_flagged_integer_and_pointer_values_at_their_own_uses() {
    let source = include_str!("fixtures/lsr_source_reuse.ll");
    for (name, post) in [
        ("flagged_integer", false),
        ("flagged_integer", true),
        ("flagged_pointer", false),
        ("flagged_pointer", true),
    ] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        let source = value(&m, f, "next");
        let user = instruction(&m, value(&m, f, "frozen"));
        let slot = m.instruction(user).unwrap().operands()[0];
        let layout = llvm_passes::x86_default_data_layout();
        let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
        let register = analysis
            .describe(header, if post { value(&m, f, "i") } else { source })
            .unwrap()
            .unwrap();
        let mut group = single_group(&m, user, slot, register.clone(), UseKind::Basic, 0);
        group.fixups[0].post_increment = post;
        let formula = Formula {
            base_regs: vec![register],
            ..Default::default()
        };
        let plan = ApplicationPlan::prepare(
            &mut analysis,
            header,
            &[(group, formula)],
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        let before = stable(&m);
        let report = ExpressionExpander::new(&mut m, f, layout, &inputs)
            .unwrap()
            .apply(&plan)
            .unwrap();
        assert!(report.inserted.is_empty(), "{name} post={post}: {report:?}");
        assert_eq!(report.rewritten_slots, 0);
        assert_eq!(m.operand(slot).unwrap().value, Some(source));
        assert_eq!(stable(&m), before);
        llvm_check(&before, false);
    }
}

#[test]
fn narrow_exit_compare_shares_the_address_counter_update() {
    let source = include_str!("fixtures/lsr_shared_post_counter.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    let wide_phis = m
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .filter(|&&i| {
            let inst = m.instruction(i).unwrap();
            inst.opcode == Opcode::Phi
                && m.value(inst.result.unwrap()).unwrap().ty == Type::Integer(64)
        })
        .count();
    assert_eq!(wide_phis, 1, "{}", stable(&m));
    let mut text = stable(&m);
    text.push_str(&source.replace("@f(", "@original("));
    text.push_str("\n@p = global [64 x i32] zeroinitializer\n@q = global [64 x i64] zeroinitializer\ndefine i32 @main() {\nentry:\n");
    for i in 0..64u64 {
        let x = i.wrapping_mul(0x9e3779b9) as u32;
        let y = i.wrapping_mul(0xd1b54a32d192ed03);
        text.push_str(&format!(" %p{i} = getelementptr [64 x i32], ptr @p, i64 0, i64 {i}\n store i32 {x}, ptr %p{i}\n %q{i} = getelementptr [64 x i64], ptr @q, i64 0, i64 {i}\n store i64 {y}, ptr %q{i}\n"));
    }
    for n in 1..=64 {
        text.push_str(&format!(" %a{n} = call i32 @f(ptr @p, ptr @q, i32 {n})\n %b{n} = call i32 @original(ptr @p, ptr @q, i32 {n})\n %ok{n} = icmp eq i32 %a{n}, %b{n}\n %all{n} = and i1 {}, %ok{n}\n", if n == 1 { "true".into() } else { format!("%all{}",n-1) }));
    }
    text.push_str(" %status = select i1 %all64, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn a_prepared_loop_shares_the_selected_counter_between_argument_and_exit_test() {
    let source = include_str!("fixtures/lsr_shared_shifted_counter.ll");
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    let header = block(&m, f, "loop");
    let phis = m
        .block(header)
        .unwrap()
        .instructions()
        .iter()
        .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
        .count();
    // The selected argument/exit counter and the unrelated running sum.
    assert_eq!(phis, 2, "{}", stable(&m));
    let mut text = stable(&m).replace("declare i64 @g(i64)\n", "");
    text.push_str(
        &source
            .replace("declare i64 @g(i64)", "")
            .replace("@f(", "@original("),
    );
    text.push_str("\ndefine i64 @g(i64 %x) {\n %square = mul i64 %x, %x\n %r = add i64 %square, 3\n ret i64 %r\n}\ndefine i32 @main() {\nentry:\n");
    for n in 0..40 {
        text.push_str(&format!(" %a{n} = call i64 @f(i64 {n})\n %b{n} = call i64 @original(i64 {n})\n %ok{n} = icmp eq i64 %a{n}, %b{n}\n %all{n} = and i1 {}, %ok{n}\n", if n == 0 { "true".into() } else { format!("%all{}",n-1) }));
    }
    text.push_str(" %status = select i1 %all39, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn delayed_phis_do_not_keep_an_extra_source_counter_cycle_alive() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let source = include_str!("fixtures/lsr_delayed_counter.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, "delayed");
        llvm_passes::strength_reduction::strength_reduce(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let header = block(&m, f, "loop");
        let counters = m
            .block(header)
            .unwrap()
            .instructions()
            .iter()
            .filter(|&&i| {
                let inst = m.instruction(i).unwrap();
                inst.opcode == Opcode::Phi
                    && m.value(inst.result.unwrap()).unwrap().ty == Type::Integer(32)
            })
            .count();
        assert_eq!(counters, 1, "budget={max_states}\n{}", stable(&m));
        let mut text = stable(&m);
        text.push_str(&source.replace("@delayed(", "@original("));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        for seed in 0..64u32 {
            let start = seed.wrapping_mul(0x9e3779b9);
            let stride = seed.wrapping_mul(997).wrapping_sub(1199);
            let trips = seed % 7 + 1;
            let expected = start.wrapping_add(stride.wrapping_mul(trips - 1));
            text.push_str(&format!(" %a{seed} = call i32 @delayed(i32 {start}, i32 {stride}, i8 {trips})\n %b{seed} = call i32 @original(i32 {start}, i32 {stride}, i8 {trips})\n %same{seed} = icmp eq i32 %a{seed}, %b{seed}\n %expected{seed} = icmp eq i32 %a{seed}, {expected}\n %ok{seed} = and i1 %same{seed}, %expected{seed}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
        }
        text.push_str(" %status = select i1 %all63, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
fn a_bounded_delayed_phi_and_post_compare_use_one_narrow_counter() {
    let mut m = llvm_parse::parse_module(include_str!("fixtures/recurrence_shifted.ll")).unwrap();
    let f = function(&m, "bounded");
    llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    let header = block(&m, f, "loop");
    let phis = m
        .block(header)
        .unwrap()
        .instructions()
        .iter()
        .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
        .count();
    assert_eq!(phis, 1, "{}", stable(&m));
    let mut text = stable(&m);
    text.push_str("\ndefine i32 @main() {\n %r = call i64 @bounded()\n %ok = icmp eq i64 %r, 9\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
fn inner_reduction_expands_an_enclosing_counter_with_a_conditional_entry() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let original = include_str!("fixtures/lsr_conditional_outer_entry.ll");
    for flags in ["nuw nsw ", ""] {
        let source = original.replace("add nuw nsw i64 %i", &format!("add {flags}i64 %i"));
        for max_states in [0, 100_000] {
            let mut m = llvm_parse::parse_module(&source).unwrap();
            let f = function(&m, "nested");
            let outer = block(&m, f, "outer");
            assert!(
                m.loop_info(f)
                    .unwrap()
                    .loop_for_header(outer)
                    .unwrap()
                    .unwrap()
                    .preheader()
                    .is_none()
            );
            let blocks = m.function(f).unwrap().blocks().to_vec();
            llvm_passes::strength_reduction::strength_reduce(
                &mut m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states },
            )
            .unwrap();
            // Expansion does not need to split the outer conditional edge.
            assert_eq!(m.function(f).unwrap().blocks(), blocks);
            let mut text = stable(&m);
            text.push_str(&source.replace("@nested(", "@original("));
            text.push_str("\ndefine i32 @main() {\nentry:\n");
            for seed in 0..32 {
                let outer_trips = seed % 7 + 1;
                let inner_trips = seed % 5 + 1;
                let enter = seed % 3 != 0;
                let expected = if enter {
                    19 * inner_trips * outer_trips * (outer_trips - 1) / 2
                        + outer_trips * inner_trips * (inner_trips - 1) / 2
                } else {
                    7
                };
                text.push_str(&format!(" %a{seed} = call i64 @nested(i1 {enter}, i8 {outer_trips}, i8 {inner_trips})\n %b{seed} = call i64 @original(i1 {enter}, i8 {outer_trips}, i8 {inner_trips})\n %same{seed} = icmp eq i64 %a{seed}, %b{seed}\n %expected{seed} = icmp eq i64 %a{seed}, {expected}\n %ok{seed} = and i1 %same{seed}, %expected{seed}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
            }
            text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
            llvm_check(&text, true);
        }
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn adjacent_inner_products_share_one_emitted_enclosing_counter() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let source = include_str!("fixtures/lsr_enclosing_offsets.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, "nested");
        llvm_passes::strength_reduction::strength_reduce(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let outer = block(&m, f, "outer");
        let phis = m
            .block(outer)
            .unwrap()
            .instructions()
            .iter()
            .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
            .count();
        // The original loop-control IV and running sum remain. The five
        // enclosing offsets share one additional counter instead of five.
        assert_eq!(phis, 3, "budget={max_states}\n{}", stable(&m));
        let mut text = stable(&m);
        text.push_str(&source.replace("@nested(", "@original("));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        for seed in 0..32 {
            let outer_trips = seed % 7 + 1;
            let inner_trips = seed % 5 + 1;
            let enter = seed % 3 != 0;
            let expected: u64 = if enter {
                (0..outer_trips)
                    .flat_map(|i| {
                        (0..inner_trips).flat_map(move |j| {
                            (0..4).map(move |offset| {
                                let x = i + j + offset;
                                x * (x + 1)
                            })
                        })
                    })
                    .sum()
            } else {
                7
            };
            text.push_str(&format!(" %a{seed} = call i64 @nested(i1 {enter}, i8 {outer_trips}, i8 {inner_trips})\n %b{seed} = call i64 @original(i1 {enter}, i8 {outer_trips}, i8 {inner_trips})\n %same{seed} = icmp eq i64 %a{seed}, %b{seed}\n %expected{seed} = icmp eq i64 %a{seed}, {expected}\n %ok{seed} = and i1 %same{seed}, %expected{seed}\n %all{seed} = and i1 {}, %ok{seed}\n", if seed == 0 { "true".into() } else { format!("%all{}",seed-1) }));
        }
        text.push_str(" %status = select i1 %all31, i32 0, i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
fn scaled_stores_keep_one_counter_and_execute_through_the_default_pipeline() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    let source = include_str!("fixtures/lsr_source_reuse.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(source).unwrap();
        let f = function(&m, "scaled_store");
        let report = llvm_passes::strength_reduction::strength_reduce(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let phis = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
            .count();
        // Initial-formula fallback may keep a separate countdown. Normal
        // search shares the source counter instead of creating a shifted one.
        assert_eq!(
            phis,
            if max_states == 0 { 2 } else { 1 },
            "{report:?}\n{}",
            stable(&m)
        );
        let mut text = stable(&m);
        text.push_str(
            &source
                .replace("@scaled_store(", "@original_scaled_store(")
                .replace("@flagged_integer(", "@original_flagged_integer(")
                .replace("@flagged_pointer(", "@original_flagged_pointer("),
        );
        text.push_str(
            r#"
@native_buffer=global [64 x i32] zeroinitializer
@original_buffer=global [64 x i32] zeroinitializer
define void @reset(ptr %buffer) {
entry:
 br label %loop
loop:
 %i=phi i64 [0,%entry],[%next,%loop]
 %p=getelementptr i32,ptr %buffer,i64 %i
 store i32 257,ptr %p
 %next=add i64 %i,1
 %more=icmp ult i64 %next,64
 br i1 %more,label %loop,label %exit
exit:
 ret void
}
define i1 @buffers_equal() {
entry:
 br label %loop
loop:
 %i=phi i64 [0,%entry],[%next,%loop]
 %all=phi i1 [true,%entry],[%both,%loop]
 %p=getelementptr i32,ptr @native_buffer,i64 %i
 %q=getelementptr i32,ptr @original_buffer,i64 %i
 %a=load i32,ptr %p
 %b=load i32,ptr %q
 %equal=icmp eq i32 %a,%b
 %both=and i1 %all,%equal
 %next=add i64 %i,1
 %more=icmp ult i64 %next,64
 br i1 %more,label %loop,label %exit
exit:
 ret i1 %both
}
define i32 @main() {
entry:
"#,
        );
        let mut index = 0;
        for offset in [0, 7, 16] {
            for n in [1, 2, 7, 16, 31, 32] {
                text.push_str(&format!(" call void @reset(ptr @native_buffer)\n call void @reset(ptr @original_buffer)\n %p{index}=getelementptr i32,ptr @native_buffer,i64 {offset}\n %q{index}=getelementptr i32,ptr @original_buffer,i64 {offset}\n call void @scaled_store(ptr %p{index},i64 {n})\n call void @original_scaled_store(ptr %q{index},i64 {n})\n %ok{index}=call i1 @buffers_equal()\n %all{index}=and i1 {},%ok{index}\n", if index==0 { "true".into() } else { format!("%all{}", index-1) }));
                index += 1;
            }
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            index - 1
        ));
        assert_eq!(index, 18);
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn a_private_phase_change_does_not_duplicate_an_existing_cheap_counter() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    const SOURCE: &str = include_str!("fixtures/lsr_private_counter_phase.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = function(&m, "tail");
        llvm_passes::strength_reduction::strength_reduce(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let phis = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::Phi)
            .count();
        assert_eq!(phis, 1, "budget={max_states}: {}", stable(&m));
        // Keep the original source and its promise, rather than deleting flags
        // to make the source fit the general expression reuse cache.
        let next = m
            .instruction(instruction(&m, value(&m, f, "next")))
            .unwrap();
        assert!(next.integer_flags().unwrap().nsw);
        let mut text = llvm_print::print_module(&m).unwrap();
        text.push_str(&SOURCE.replace("@tail(", "@original("));
        text.push_str("define i32 @main(){\nentry:\n");
        for (index, n) in [
            i32::MIN,
            -1,
            0,
            1,
            2,
            3,
            4,
            5,
            7,
            16,
            31,
            32,
            63,
            127,
            256,
            1025,
        ]
        .into_iter()
        .enumerate()
        {
            let expected = if n <= 1 { n } else { n % 2 };
            text.push_str(&format!(" %old{index}=call i32 @original(i32 {n})\n %new{index}=call i32 @tail(i32 {n})\n %same{index}=icmp eq i32 %old{index},%new{index}\n %expected{index}=icmp eq i32 %new{index},{expected}\n %ok{index}=and i1 %same{index},%expected{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()} else {format!("%all{}",index-1)}));
        }
        text.push_str(" %status=select i1 %all15,i32 0,i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
fn phase_source_retention_does_not_block_sharing_with_other_counters_or_arithmetic() {
    for separate_counter in [false, true] {
        let second = if separate_counter {
            "%b=phi i8 [0,%entry],[%bn,%loop]"
        } else {
            ""
        };
        let arithmetic = if separate_counter {
            "%bn=add nuw i8 %b,1"
        } else {
            "%b=add i8 %a,7"
        };
        let source = format!(
            "define i8 @f(i8 %n) {{\nentry:\n br label %loop\nloop:\n %a=phi i8 [0,%entry],[%an,%loop]\n {second}\n %an=add nsw i8 %a,1\n {arithmetic}\n %seen=xor i8 %a,%b\n %done=icmp eq i8 %an,%n\n br i1 %done,label %exit,label %loop\nexit:\n ret i8 %seen\n}}\n"
        );
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let h = block(&m, f, "loop");
        let a = value(&m, f, "a");
        let b = value(&m, f, "b");
        let user = instruction(&m, value(&m, f, "seen"));
        let slots = m.instruction(user).unwrap().operands().to_vec();
        let layout = llvm_passes::x86_default_data_layout();
        let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
        let a_expression = analysis.describe(h, a).unwrap().unwrap();
        let b_expression = analysis.describe(h, b).unwrap().unwrap();
        let mut shifted = a_expression.clone();
        let one = analysis.expressions_mut().constant(8, 1).unwrap();
        shifted.start = analysis
            .expressions_mut()
            .add(&shifted.start, &one, 1)
            .unwrap();
        let selected = vec![
            (
                single_group(&m, user, slots[0], a_expression, UseKind::Basic, 0),
                Formula {
                    base_regs: vec![shifted.clone()],
                    unfolded_offset: -1,
                    ..Default::default()
                },
            ),
            (
                single_group(&m, user, slots[1], b_expression, UseKind::Basic, 0),
                Formula {
                    base_regs: vec![shifted],
                    unfolded_offset: if separate_counter { -1 } else { 6 },
                    ..Default::default()
                },
            ),
        ];
        let plan = ApplicationPlan::prepare(
            &mut analysis,
            h,
            &selected,
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        let inputs = ExpansionInputs::capture(analysis).unwrap();
        let report = ExpressionExpander::new(&mut m, f, layout, &inputs)
            .unwrap()
            .apply(&plan)
            .unwrap();
        assert_eq!(
            report.rewritten_slots, 2,
            "separate_counter={separate_counter}"
        );
        assert_ne!(m.operand(slots[0]).unwrap().value, Some(a));
        assert_ne!(m.operand(slots[1]).unwrap().value, Some(b));
        if separate_counter {
            assert_eq!(
                m.operand(slots[0]).unwrap().value,
                m.operand(slots[1]).unwrap().value
            );
        }
        let mut text = stable(&m);
        text.push_str(&source.replace("@f(", "@original("));
        text.push_str("define i32 @main(){\nentry:\n");
        for n in 1..=64 {
            let expected = if separate_counter {
                0
            } else {
                (n - 1) ^ (n + 6)
            };
            text.push_str(&format!(" %old{n}=call i8 @original(i8 {n})\n %new{n}=call i8 @f(i8 {n})\n %same{n}=icmp eq i8 %old{n},%new{n}\n %expected{n}=icmp eq i8 %new{n},{expected}\n %ok{n}=and i1 %same{n},%expected{n}\n %all{n}=and i1 {},%ok{n}\n",if n==1 {"true".into()} else {format!("%all{}",n-1)}));
        }
        text.push_str(" %status=select i1 %all64,i32 0,i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn pointer_phase_retention_keeps_one_update_and_returns_the_original_address() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    const SOURCE: &str = "define ptr @scan(ptr %p) {
entry:
 br label %loop
loop:
 %q=phi ptr [%p,%entry],[%next,%loop]
 %c=load i8,ptr %q,align 1
 %more=icmp eq i8 %c,32
 %next=getelementptr i8,ptr %q,i64 1
 br i1 %more,label %loop,label %exit
exit:
 ret ptr %q
}\n";
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let f = function(&m, "scan");
        llvm_passes::strength_reduction::strength_reduce(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            SelectionOptions { max_states },
        )
        .unwrap();
        let geps = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .filter(|&&i| m.instruction(i).unwrap().opcode == Opcode::GetElementPtr)
            .count();
        assert_eq!(geps, 1, "budget={max_states}: {}", stable(&m));
        let mut text = stable(&m);
        text.push_str(&SOURCE.replace("@scan(", "@original("));
        for n in 0..64 {
            let data = format!("{}{}", "\\20".repeat(n), "\\00".repeat(64 - n));
            text.push_str(&format!(
                "@buffer{n}=global [64 x i8] c\"{data}\",align 1\n"
            ));
        }
        text.push_str("define i32 @main(){\nentry:\n");
        for n in 0..64 {
            text.push_str(&format!(" %old{n}=call ptr @original(ptr @buffer{n})\n %new{n}=call ptr @scan(ptr @buffer{n})\n %same{n}=icmp eq ptr %old{n},%new{n}\n %expected{n}=icmp eq ptr %new{n},getelementptr ([64 x i8],ptr @buffer{n},i64 0,i64 {n})\n %ok{n}=and i1 %same{n},%expected{n}\n %all{n}=and i1 {},%ok{n}\n",if n==0 {"true".into()} else {format!("%all{}",n-1)}));
        }
        text.push_str(" %status=select i1 %all63,i32 0,i32 1\n ret i32 %status\n}\n");
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn a_guarded_stable_outer_counter_does_not_need_a_second_offset_counter() {
    use llparse::llvm_analysis::lsr_selection::SelectionOptions;
    const INPUT: &str = include_str!("fixtures/lsr_guarded_enclosing_counter.ll");
    for frozen_start in [false, true] {
        let source = if frozen_start {
            INPUT
                .replace("i32 noundef %start", "i32 %start")
                .replace("entry:\n", "entry:\n  %fixed=freeze i32 %start\n")
                .replace("[%start, %entry]", "[%fixed, %entry]")
        } else {
            INPUT.to_owned()
        };
        for max_states in [0, 100_000] {
            let mut m = llvm_parse::parse_module(&source).unwrap();
            let f = function(&m, "nested");
            let depth = value(&m, f, "depth");
            let next_depth = instruction(&m, value(&m, f, "next_depth"));
            llvm_passes::strength_reduction::strength_reduce(
                &mut m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states },
            )
            .unwrap();
            let outer = block(&m, f, "outer");
            let counters = m
                .block(outer)
                .unwrap()
                .instructions()
                .iter()
                .filter(|&&id| {
                    let i = m.instruction(id).unwrap();
                    i.opcode == Opcode::Phi
                        && m.value(i.result.unwrap()).unwrap().ty == Type::Integer(32)
                })
                .count();
            assert_eq!(
                counters,
                1,
                "frozen={frozen_start}, budget={max_states}: {}",
                stable(&m)
            );
            assert!(
                m.instruction(next_depth)
                    .unwrap()
                    .integer_flags()
                    .unwrap()
                    .nsw
            );
            let inner = block(&m, f, "inner");
            let uses_original_start = m.block(inner).unwrap().instructions().iter().any(|&id| {
                m.instruction(id)
                    .unwrap()
                    .phi_incomings()
                    .is_some_and(|incoming| {
                        incoming.into_iter().any(|edge| {
                            let source = m.operand(edge.value).unwrap().value.unwrap();
                            let ValueKind::Instruction(source) = m.value(source).unwrap().kind
                            else {
                                return false;
                            };
                            let source = m.instruction(source).unwrap();
                            matches!(source.opcode, Opcode::Add | Opcode::Sub)
                                && source
                                    .operands()
                                    .iter()
                                    .any(|&slot| m.operand(slot).unwrap().value == Some(depth))
                        })
                    })
            });
            assert!(uses_original_start, "{}", stable(&m));
            let mut text = stable(&m).replace("declare void @tick()\n", "");
            text.push_str(
                &source
                    .replace("declare void @tick()\n", "")
                    .replace("@nested(", "@original("),
            );
            text.push_str("@ticks=global i64 0\ndefine void @tick(){\n %old=load i64,ptr @ticks\n %new=add i64 %old,1\n store i64 %new,ptr @ticks\n ret void\n}\ndefine i32 @main(){\nentry:\n");
            let mut index = 0;
            for start in [-4i32, -1, 0, 1, 2, 7, 16] {
                for trips in [0u8, 1, 2, 3, 7] {
                    let iterations = i32::from(trips.max(1));
                    let expected = start + iterations - 1;
                    let ticks: i32 = (0..iterations).map(|i| (start + i).max(0)).sum();
                    text.push_str(&format!(" store i64 0,ptr @ticks\n %old{index}=call i32 @original(i32 {start},i8 {trips})\n %oldticks{index}=load i64,ptr @ticks\n store i64 0,ptr @ticks\n %new{index}=call i32 @nested(i32 {start},i8 {trips})\n %newticks{index}=load i64,ptr @ticks\n %same{index}=icmp eq i32 %old{index},%new{index}\n %expected{index}=icmp eq i32 %new{index},{expected}\n %counts{index}=icmp eq i64 %oldticks{index},%newticks{index}\n %ticks{index}=icmp eq i64 %newticks{index},{ticks}\n %returns{index}=and i1 %same{index},%expected{index}\n %calls{index}=and i1 %counts{index},%ticks{index}\n %ok{index}=and i1 %returns{index},%calls{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()} else {format!("%all{}",index-1)}));
                    index += 1;
                }
            }
            text.push_str(&format!(
                " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
                index - 1
            ));
            llvm_check(&text, true);
        }
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn guarded_counter_reuse_requires_a_stable_source_and_a_consuming_dominator() {
    const INPUT: &str = include_str!("fixtures/lsr_guarded_enclosing_counter.ll");
    let bypass=INPUT.replace("i8 %trips)","i8 %trips,i1 %run)").replace("  %positive = icmp sgt i32 %depth, 0\n  br i1 %positive, label %inner, label %latch","  br i1 %run,label %guard,label %inner\nguard:\n  %positive=icmp sgt i32 %depth,0\n  br i1 %positive,label %inner,label %latch").replace("[0, %outer], [%next_j, %inner]","[0, %outer], [0, %guard], [%next_j, %inner]");
    for source in [
        INPUT.replace("i32 noundef %start", "i32 %start"),
        INPUT.replace(
            "  br i1 %positive,",
            "  %frozen=freeze i1 %positive\n  br i1 %frozen,",
        ),
        INPUT
            .replace("i8 %trips)", "i8 %trips,i1 %run)")
            .replace("br i1 %positive,", "br i1 %run,"),
        bypass,
    ] {
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "nested");
        // Check expansion's guarded-source policy before later congruence
        // cleanup can replace a promised counter with a proven plain phase.
        let inner = block(&m, f, "inner");
        assert!(llvm_passes::simplify_loop(&mut m, inner).unwrap().is_some());
        llvm_passes::reduce_simple_countdown_in_loop(&mut m, inner).unwrap();
        llvm_passes::apply_lsr_solution_in_loop(
            &mut m,
            inner,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
            Default::default(),
        )
        .unwrap();
        let outer = block(&m, f, "outer");
        let counters = m
            .block(outer)
            .unwrap()
            .instructions()
            .iter()
            .filter(|&&id| {
                let i = m.instruction(id).unwrap();
                i.opcode == Opcode::Phi
                    && m.value(i.result.unwrap()).unwrap().ty == Type::Integer(32)
            })
            .count();
        assert_eq!(counters, 2, "{source}\n{}", stable(&m));
        llvm_check(&stable(&m), false);
    }
}
