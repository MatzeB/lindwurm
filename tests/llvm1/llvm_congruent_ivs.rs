use llparse::llvm_ir::{BlockId, FunctionId, InstructionId, Module, ValueKind};
use llparse::{llvm_parse, llvm_passes};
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
fn instruction(m: &Module, f: FunctionId, name: &str) -> InstructionId {
    m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| m.block(b).unwrap().instructions())
        .copied()
        .find(|&i| {
            m.instruction(i)
                .unwrap()
                .result
                .is_some_and(|v| m.name(v).unwrap() == Some(name))
        })
        .unwrap()
}
const POISON_LAG: &str = include_str!("../fixtures/recurrence_poison_lag.ll");

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn counters_observed_only_after_truncation_can_share_low_bits() {
    const INPUT: &str = include_str!("../fixtures/lsr_low_observed_counter.ll");
    let wide = INPUT.replace("i8", "i129").replace(
        "%wide = zext i129 %source to i64",
        "%wide = trunc i129 %source to i64",
    );
    for input in [
        INPUT.to_owned(),
        INPUT.replace("%narrowed, -2", "%narrowed, 14"),
        INPUT.replace("%small, -1", "%small, 0"),
        INPUT.replace(
            "%source_next = add i8 %source, -2",
            "%source_next = sub i8 %source, 2",
        ),
        INPUT.replace(
            "%narrowed_next = add i8 %narrowed, -2",
            "%narrowed_next = sub i8 %narrowed, 2",
        ),
        wide,
    ] {
        let mut m = llvm_parse::parse_module(&input).unwrap();
        let f = function(&m, "low_counter");
        let h = block(&m, f, "loop");
        let target = instruction(&m, f, "narrowed");
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert_eq!(report.merged_phis, 1, "{report:?}");
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        assert!(m.instruction(target).is_err());
        m.verify().unwrap();
        assert!(
            !llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap()
                .changed()
        );
        llvm_check(&llparse::llvm_print::print_module(&m).unwrap(), false);
    }
}

#[test]
fn low_bit_counter_sharing_rejects_promises_extra_dependencies_and_wide_reads() {
    const INPUT: &str = include_str!("../fixtures/lsr_low_observed_counter.ll");
    let extra_dependency = INPUT.replace("  %small =", "  %tainted = add nsw i8 %seed, 1\n  %zero = sub i8 %tainted, %tainted\n  %extra = add i8 %seed, %zero\n  %small =")
        .replace("[%seed, %entry]", "[%extra, %entry]");
    let other_seed = INPUT
        .replace("i8 %bias,", "i8 noundef %other, i8 %bias,")
        .replace("%small = trunc i8 %seed", "%small = trunc i8 %other");
    let wide_read = INPUT.replace("  %sum = add i64 %one, %value", "  %escaped = zext i8 %narrowed to i64\n  %two = add i64 %one, %escaped\n  %sum = add i64 %two, %value");
    let next_read = INPUT.replace("  ret i64 %sum", "  %next_wide = zext i8 %narrowed_next to i64\n  %answer = add i64 %sum, %next_wide\n  ret i64 %answer");
    let inputs = [
        INPUT.replace("i8 noundef %seed", "i8 %seed"),
        INPUT.replace("%source_next = add", "%source_next = add nsw"),
        INPUT.replace("%source_next = add", "%source_next = add nuw"),
        INPUT.replace("%narrowed_next = add", "%narrowed_next = add nuw"),
        INPUT.replace("%narrowed_next = add", "%narrowed_next = add nsw"),
        INPUT.replace("%biased = add", "%biased = add nuw"),
        INPUT.replace("%biased = add", "%biased = add nsw"),
        INPUT.replace("%low = trunc", "%low = trunc nuw"),
        INPUT.replace("%small = trunc", "%small = trunc nuw"),
        INPUT.replace("%initial = zext", "%initial = zext nneg"),
        INPUT.replace("%narrowed, -2", "%narrowed, -3"),
        INPUT.replace(
            "%biased = add i8 %narrowed, %bias",
            "%biased = lshr i8 %narrowed, 4",
        ),
        INPUT
            .replace("%biased to i4", "%biased to i5")
            .replace("zext i4 %low", "zext i5 %low"),
        INPUT.replace("[%seed, %entry]", "[undef, %entry]"),
        INPUT.replace("[%seed, %entry]", "[poison, %entry]"),
        INPUT.replace("%wide = zext i8 %source to i64", "%wide = add i64 0, 0"),
        INPUT.replace("%source, -2\n", "%source, -2, !annotation !0\n") + "\n!0 = !{!\"keep\"}\n",
        INPUT.replace(
            "%biased = add i8 %narrowed, %bias",
            "%biased = add i8 %narrowed, %bias, !annotation !0",
        ) + "\n!0 = !{!\"keep\"}\n",
        extra_dependency,
        other_seed,
        wide_read,
        next_read,
    ];
    for (index, input) in inputs.iter().enumerate() {
        let mut m = llvm_parse::parse_module(input).unwrap();
        let f = function(&m, "low_counter");
        let h = block(&m, f, "loop");
        let before = llparse::llvm_print::print_module(&m).unwrap();
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert!(!report.changed(), "case {index}: {report:?}\n{input}");
        assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
        llvm_check(&before, false);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn low_bit_counter_views_preserve_wrapping_hashes_and_early_stops() {
    const INPUT: &str = include_str!("../fixtures/lsr_low_observed_counter.ll");
    let mut m = llvm_parse::parse_module(INPUT).unwrap();
    let f = function(&m, "low_counter");
    let h = block(&m, f, "loop");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(report.merged_phis, 1);
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    let mut text = llparse::llvm_print::print_module(&m).unwrap();
    // The defined control changes the new offset by one, retaining the same
    // loop control and all full-width source observations.
    let biased = instruction(&m, f, "biased");
    let view = m
        .operand(m.instruction(biased).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    let ValueKind::Instruction(view) = m.value(view).unwrap().kind else {
        panic!()
    };
    let wrong = m
        .add_integer_constant(llparse::llvm_ir::Type::Integer(8), -2)
        .unwrap();
    m.set_operand(m.instruction(view).unwrap().operands()[1], wrong)
        .unwrap();
    m.set_name(m.function(f).unwrap().value, Some("bad_counter".into()))
        .unwrap();
    m.verify().unwrap();
    text += &llparse::llvm_print::print_module(&m).unwrap();
    text += &INPUT.replace("@low_counter(", "@original_counter(");
    let mut cases = vec![];
    for seed in 0..256i32 {
        for bias in [0, 7, 16, 255] {
            for trips in [1, 7, 17] {
                for early in [0, 3] {
                    let count = if early == 0 { trips } else { trips.min(early) };
                    let mut expected = 0u64;
                    for i in 0..count {
                        let wide = (seed - 2 * i).rem_euclid(256) as u64;
                        let low = (seed - 1 - 2 * i + bias).rem_euclid(16) as u64;
                        expected = expected
                            .wrapping_mul(131)
                            .wrapping_add(wide)
                            .wrapping_add(low);
                    }
                    cases.push(format!("{{i8,i8,i16,i16,i64}} {{i8 {seed},i8 {bias},i16 {trips},i16 {early},i64 {expected}}}"));
                }
            }
        }
    }
    assert_eq!(cases.len(), 6144);
    let table = format!("[{} x {{i8,i8,i16,i16,i64}}]", cases.len());
    text += &format!("\n@cases = constant {table} [{}]\n", cases.join(",\n"));
    text += &format!(
        r#"
define i32 @main() {{
entry: br label %loop
loop:
 %i = phi i64 [0,%entry],[%next,%loop]
 %all = phi i1 [true,%entry],[%ok,%loop]
 %caught = phi i1 [false,%entry],[%detected,%loop]
 %row = getelementptr {table}, ptr @cases, i64 0, i64 %i
 %seed = load i8, ptr %row
 %bp = getelementptr {{i8,i8,i16,i16,i64}}, ptr %row, i64 0, i32 1
 %bias = load i8, ptr %bp
 %tp = getelementptr {{i8,i8,i16,i16,i64}}, ptr %row, i64 0, i32 2
 %trips = load i16, ptr %tp
 %ep = getelementptr {{i8,i8,i16,i16,i64}}, ptr %row, i64 0, i32 3
 %early = load i16, ptr %ep
 %xp = getelementptr {{i8,i8,i16,i16,i64}}, ptr %row, i64 0, i32 4
 %expected = load i64, ptr %xp
 %old = call i64 @original_counter(i8 %seed,i8 %bias,i16 %trips,i16 %early)
 %new = call i64 @low_counter(i8 %seed,i8 %bias,i16 %trips,i16 %early)
 %bad = call i64 @bad_counter(i8 %seed,i8 %bias,i16 %trips,i16 %early)
 %a = icmp eq i64 %old,%expected
 %b = icmp eq i64 %new,%expected
 %diff = icmp ne i64 %bad,%expected
 %detected = or i1 %caught,%diff
 %both = and i1 %a,%b
 %ok = and i1 %all,%both
 %next = add i64 %i,1
 %done = icmp eq i64 %next,6144
 br i1 %done,label %exit,label %loop
exit:
 %complete = and i1 %ok,%detected
 %status = select i1 %complete,i32 0,i32 1
 ret i32 %status
}}
"#
    );
    llvm_check(&text, true);
}

#[test]
fn a_lag_that_recovers_from_poison_must_not_become_a_strict_self_recurrence() {
    let mut m = llvm_parse::parse_module(POISON_LAG).unwrap();
    let f = function(&m, "poison_lag");
    let h = block(&m, f, "loop");
    let t = m
        .instruction(instruction(&m, f, "t"))
        .unwrap()
        .result
        .unwrap();
    llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout()).unwrap();
    let ret = *m
        .block(block(&m, f, "exit"))
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    assert_eq!(
        m.operand(m.instruction(ret).unwrap().operands()[0])
            .unwrap()
            .value,
        Some(t)
    );
}

const SOURCE: &str = include_str!("../fixtures/lsr_congruent_ivs.ll");
#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn cleanup_proves_poison_provenance_before_sharing_phis_and_updates() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let cases: Vec<_> = m
        .functions()
        .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
        .collect();
    for (f, name) in cases {
        let h = block(&m, f, "loop");
        let a = instruction(&m, f, "a");
        let b = instruction(&m, f, "b");
        let before = llparse::llvm_print::print_module(&m).unwrap();
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap_or_else(|e| panic!("{name}: {e}"));
        match name.as_str() {
            "different_poison" | "different_start" | "different_step" => {
                assert!(!report.changed(), "{name}: {report:?}");
                assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
            }
            "constant" => assert_eq!(report.constant_phis, 2),
            _ => {
                assert_eq!(report.merged_phis, 1, "{name}: {report:?}");
                assert_eq!(
                    report.merged_increments,
                    usize::from(name != "late_step"),
                    "{name}: {report:?}"
                );
            }
        }
        assert_eq!(
            report.moved_increments,
            usize::from(matches!(name.as_str(), "hoist" | "cross_block")),
            "{name}"
        );
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        if name == "weaker_source" || name == "canceled_initial" {
            assert!(m.instruction(a).is_err());
            assert!(m.instruction(b).is_ok());
        } else if report.merged_phis != 0 {
            assert!(m.instruction(a).is_ok());
            assert!(m.instruction(b).is_err());
        }
        assert!(
            !llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap()
                .changed(),
            "{name}"
        );
    }
    let text = llparse::llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llparse::llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    llvm_check(&text, false);
}
fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-congruent-{}-{}.ll",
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
#[test]
fn cleanup_executes_like_original_at_wrapping_and_defined_flagged_boundaries() {
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let functions: Vec<_> = m
            .functions()
            .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
            .collect();
        for (f, _) in &functions {
            let h = block(&m, *f, "loop");
            if pipeline {
                llvm_passes::x86_strength_reduce(&mut m, *f).unwrap();
            } else {
                llvm_passes::replace_congruent_ivs(
                    &mut m,
                    h,
                    llvm_passes::x86_default_data_layout(),
                )
                .unwrap();
                llvm_passes::eliminate_dead_code(&mut m, *f).unwrap();
            }
        }

        let mut text = llparse::llvm_print::print_module(&m).unwrap();
        text.push_str(&SOURCE.replace("@", "@original_"));
        text.push_str("\ndefine i32 @main(){\nentry:\n");
        let mut count = 0;
        for (_, name) in functions {
            for n in 0..8 {
                for seed in 0..16 {
                    let result = if name == "pointer" { "i64" } else { "i8" };
                    let (start, step) = if matches!(name.as_str(), "flagged" | "weaker_source") {
                        (seed - 8, 1)
                    } else {
                        (seed * 17 - 128, seed * 13 - 91)
                    };
                    let args = if name == "pointer" {
                        format!("ptr inttoptr (i64 4096 to ptr), i8 {n}")
                    } else {
                        format!("i8 {start}, i8 {step}, i8 {n}")
                    };
                    text.push_str(&format!(" %old{count} = call {result} @original_{name}({args})\n %new{count} = call {result} @{name}({args})\n %ok{count} = icmp eq {result} %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n",if count==0{"true".into()}else{format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        assert_eq!(count, 1664);
        llvm_check(&text, true);
    }
}

#[test]
fn cleanup_retargets_debug_operands_without_using_debug_names_as_identity() {
    let source = SOURCE
        .split("define i8 @hoist")
        .next()
        .unwrap()
        .replace(
            "@plain(i8 %start, i8 %step, i8 %n) {",
            "@plain(i8 %start, i8 %step, i8 %n) !dbg !5 {",
        )
        .replace(
            "  %a.next = add",
            "  #dbg_value(i8 %b, !10, !DIExpression(), !7)\n  %a.next = add",
        );
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 8")
        .replace("name: \"scale\"", "name: \"plain\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "plain");
    let h = block(&m, f, "loop");
    let a = m
        .instruction(instruction(&m, f, "a"))
        .unwrap()
        .result
        .unwrap();
    let b = m
        .instruction(instruction(&m, f, "b"))
        .unwrap()
        .result
        .unwrap();
    let debug: Vec<_> = m
        .value_uses(b)
        .unwrap()
        .into_iter()
        .filter(|u| {
            matches!(
                u.owner,
                llparse::llvm_ir::OperandOwner::MetadataAsValue(_)
                    | llparse::llvm_ir::OperandOwner::DebugRecord(_)
            )
        })
        .collect();
    assert_eq!(debug.len(), 1);
    m.set_name(b, Some("a".into())).unwrap(); // Identical debug names remain distinct native IDs.
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(report.merged_phis, 1);
    for user in debug {
        let slot = m.operand(user.operand).unwrap();
        assert_eq!(slot.value, Some(a));
        assert_eq!(slot.owner, user.owner);
    }
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    llvm_check(&llparse::llvm_print::print_module(&m).unwrap(), false);
}
#[test]
fn cleanup_is_not_limited_to_the_expanders_short_chain_heuristic() {
    let mut source = SOURCE
        .split("define i8 @hoist")
        .next()
        .unwrap()
        .replace("%a.next = add i8 %a, %step", "%a.next = add i8 %a.9, 1")
        .replace("%b.next = add i8 %b, %step", "%b.next = add i8 %b, 10");
    let mut chain = String::new();
    for i in 1..=9 {
        chain.push_str(&format!(
            "  %a.{i} = add i8 {}, 1\n",
            if i == 1 {
                "%a".into()
            } else {
                format!("%a.{}", i - 1)
            }
        ));
    }
    source = source.replace("  %a.next = add", &(chain + "  %a.next = add"));
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "plain");
    let h = block(&m, f, "loop");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(report.merged_phis, 1);
    assert_eq!(report.merged_increments, 1);
    llvm_check(&llparse::llvm_print::print_module(&m).unwrap(), false);
}
#[test]
fn nonintegral_pointer_congruence_and_invalid_headers_are_not_guessed() {
    let source = SOURCE.split("define i64 @pointer").nth(1).unwrap();
    let source = ("define i64 @pointer".to_owned() + source)
        .replace("ptr", "ptr addrspace(1)")
        .replace("getelementptr addrspace(1)", "getelementptr")
        .replace("ptr addrspace(1)toint", "ptrtoint");
    let mut m = llvm_parse::parse_module(
        &("target datalayout = \"e-p1:64:64-ni:1\"\n".to_owned() + &source),
    )
    .unwrap();
    let f = function(&m, "pointer");
    let h = block(&m, f, "loop");
    let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
        &m,
        llvm_passes::x86_default_data_layout(),
    );
    let before = format!("{m:?}");
    assert!(
        !llvm_passes::replace_congruent_ivs(&mut m, h, &layout)
            .unwrap()
            .changed()
    );
    assert_eq!(format!("{m:?}"), before);
    let entry = block(&m, f, "entry");
    let error = llvm_passes::replace_congruent_ivs(&mut m, entry, &layout).unwrap_err();
    assert!(
        matches!(error,llvm_passes::CongruentIvError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(b)) if b==entry)
    );
    assert!(matches!(
        llvm_passes::StrengthReduceError::from(error),
        llvm_passes::StrengthReduceError::CongruentIvs(_)
    ));
    assert_eq!(format!("{m:?}"), before);
}
#[test]
fn a_canceled_initial_dependency_never_poisoned_a_previously_defined_counter() {
    let mut m =
        llvm_parse::parse_module(include_str!("../fixtures/lsr_congruent_poison_initial.ll"))
            .unwrap();
    let f = function(&m, "poison_lag");
    let h = block(&m, f, "loop");
    let b = m
        .instruction(instruction(&m, f, "b"))
        .unwrap()
        .result
        .unwrap();
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    // `%a` only feeds its own increment: a dead counter takes no part (Python has deleted
    // such cycles by then) and is left to dead code elimination.
    assert_eq!(report.merged_phis, 0);
    let ret = *m
        .block(block(&m, f, "exit"))
        .unwrap()
        .instructions()
        .last()
        .unwrap();
    assert_eq!(
        m.operand(m.instruction(ret).unwrap().operands()[0])
            .unwrap()
            .value,
        Some(b)
    );
    let mut text = llparse::llvm_print::print_module(&m).unwrap();
    text.push_str("\ndefine i32 @main(){\n %v = call i64 @poison_lag(i64 poison)\n %ok = icmp eq i64 %v, 0\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn the_pipeline_cleans_affected_ancestors_without_changing_nested_results() {
    use llparse::llvm_analysis::{
        lsr_policy::X86StrengthReductionPolicy, lsr_selection::SelectionOptions,
    };
    const SOURCE: &str = include_str!("../fixtures/lsr_enclosing_cleanup.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        for (name, expected_headers) in [
            ("nested", vec!["outer"]),
            ("nested_three", vec!["parent", "outer"]),
        ] {
            let f = function(&m, name);
            let report = llvm_passes::run_lsr_pipeline(
                &mut m,
                f,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default(),
                SelectionOptions { max_states },
            )
            .unwrap();
            assert_eq!(report.loops.len(), 1);
            assert!(report.changed());
            if max_states != 0 {
                let headers: Vec<_> = report
                    .enclosing_congruent_ivs
                    .iter()
                    .map(|(h, cleanup)| {
                        assert!(cleanup.merged_phis > 0);
                        m.name(m.block(*h).unwrap().value).unwrap().unwrap()
                    })
                    .collect();
                assert_eq!(headers, expected_headers, "{report:?}");
                assert!(report.enclosing_removed_instructions > 0);
                if name == "nested" {
                    let outer = block(&m, f, "outer");
                    let phis = m
                        .block(outer)
                        .unwrap()
                        .instructions()
                        .iter()
                        .filter(|&&i| {
                            m.instruction(i).unwrap().opcode == llparse::llvm_ir::Opcode::Phi
                        })
                        .count();
                    assert!(phis <= 3, "redundant parent counter: {phis}");
                }
            }
        }
        m.verify().unwrap();
        let mut text = llparse::llvm_print::print_module(&m).unwrap();
        text.push_str(
            &SOURCE
                .replace("@nested(", "@original_nested(")
                .replace("@nested_three(", "@original_nested_three("),
        );
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut index = 0;
        let mut append = |name: &str, arguments: &str, expected: u64| {
            text.push_str(&format!(" %a{index}=call i64 @{name}({arguments})\n %b{index}=call i64 @original_{name}({arguments})\n %same{index}=icmp eq i64 %a{index},%b{index}\n %expected{index}=icmp eq i64 %a{index},{expected}\n %ok{index}=and i1 %same{index},%expected{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()}else{format!("%all{}",index-1)}));
            index += 1;
        };
        for n in [0u64, 1, 2, 3, 7] {
            for k in [0u64, 1, 2, 4, 9] {
                let expected = (0..n.max(1))
                    .map(|i| i * i + (0..k.max(1)).map(|j| i + j).sum::<u64>())
                    .sum();
                append("nested", &format!("i64 {n},i64 {k}"), expected);
            }
        }
        for n in [0u64, 1, 2, 3] {
            for rows in [0u64, 1, 2, 4] {
                for k in [0u64, 1, 2, 5] {
                    let expected = (0..n.max(1))
                        .map(|p| {
                            p * p
                                + (0..rows.max(1))
                                    .map(|i| i * i + (0..k.max(1)).map(|j| p + i + j).sum::<u64>())
                                    .sum::<u64>()
                        })
                        .sum();
                    append(
                        "nested_three",
                        &format!("i64 {n},i64 {rows},i64 {k}"),
                        expected,
                    );
                }
            }
        }
        assert_eq!(index, 89);
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            index - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn a_no_use_inner_loop_does_not_trigger_unrelated_parent_cleanup() {
    let source = "define i64 @f(i64 %n, i1 %leave) {
entry:
 br label %outer
outer:
 %i = phi i64 [0, %entry], [%next, %latch]
 %copy = phi i64 [0, %entry], [%copy_next, %latch]
 br label %inner
inner:
 br i1 %leave, label %latch, label %inner
latch:
 %next = add i64 %i, 1
 %copy_next = add i64 %copy, 1
 %again = icmp ult i64 %next, %n
 br i1 %again, label %outer, label %exit
exit:
 %sum = add i64 %i, %copy
 ret i64 %sum
}";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let before = llparse::llvm_print::print_module(&m).unwrap();
    let report = llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    assert!(report.enclosing_congruent_ivs.is_empty());
    assert_eq!(report.enclosing_removed_instructions, 0);
    assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
}

#[test]
fn plain_constant_shifts_preserve_counter_dependencies() {
    for shifted_step in [false, true] {
        let (starts, steps) = if shifted_step {
            (
                "%sa=add i8 %x,0\n %sb=add i8 %x,0",
                "%da=shl i8 %s,1\n %db=mul nsw i8 %s,2",
            )
        } else {
            (
                "%sa=shl i8 %x,1\n %sb=mul nsw i8 %x,2",
                "%da=add i8 2,0\n %db=add i8 2,0",
            )
        };
        let source = format!(
            "define i8 @f(i8 %x,i8 %s,i32 %n) {{
entry:
 {starts}
 {steps}
 br label %loop
loop:
 %a=phi i8 [%sa,%entry],[%an,%loop]
 %b=phi i8 [%sb,%entry],[%bn,%loop]
 %i=phi i32 [0,%entry],[%next,%loop]
 %an=add i8 %a,%da
 %bn=add i8 %b,%db
 %next=add i32 %i,1
 %done=icmp eq i32 %next,%n
 br i1 %done,label %exit,label %loop
exit:
 %sum=add i8 %a,%b
 ret i8 %sum
}}\n"
        );
        for guarded in [
            source.replace("shl i8", "shl nuw i8"),
            source.replace("shl i8", "shl nsw i8"),
            source
                .replace("shl i8 %x,1", "shl i8 %x,8")
                .replace("shl i8 %s,1", "shl i8 %s,8"),
            source
                .replace("shl i8 %x,1", "shl i8 %x,%s")
                .replace("shl i8 %s,1", "shl i8 %s,%x"),
        ] {
            let mut guarded_module = llvm_parse::parse_module(&guarded).unwrap();
            let guarded_function = function(&guarded_module, "f");
            let guarded_header = block(&guarded_module, guarded_function, "loop");
            let report = llvm_passes::replace_congruent_ivs(
                &mut guarded_module,
                guarded_header,
                llvm_passes::x86_default_data_layout(),
            )
            .unwrap();
            assert_eq!(report.merged_phis, 0, "{guarded}: {report:?}");
            llvm_check(
                &llparse::llvm_print::print_module(&guarded_module).unwrap(),
                false,
            );
        }
        let mut m = llvm_parse::parse_module(&source).unwrap();
        let f = function(&m, "f");
        let h = block(&m, f, "loop");
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert_eq!(
            report.merged_phis, 1,
            "shifted_step={shifted_step}: {report:?}"
        );
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        let mut text = llparse::llvm_print::print_module(&m).unwrap();
        text.push_str(&source.replace("@f", "@original_f"));
        text.push_str("define i32 @main(){\nentry:\n");
        let mut count = 0;
        for seed in [-64i32, -1, 0, 1, 63] {
            for step in [-64i32, -1, 0, 1, 63] {
                for n in [1, 2, 3, 7, 16, 130, 257] {
                    let expected = if shifted_step {
                        2 * seed + 4 * step * (n - 1)
                    } else {
                        4 * seed + 4 * (n - 1)
                    } as i8;
                    text.push_str(&format!(" %old{count}=call i8 @original_f(i8 {seed},i8 {step},i32 {n})\n %new{count}=call i8 @f(i8 {seed},i8 {step},i32 {n})\n %eq{count}=icmp eq i8 %old{count},%new{count}\n %expected{count}=icmp eq i8 %new{count},{expected}\n %ok{count}=and i1 %eq{count},%expected{count}\n %all{count}=and i1 {},%ok{count}\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn the_pipeline_shares_a_shifted_start_with_the_original_promised_counter() {
    const INPUT: &str = include_str!("../fixtures/lsr_shifted_start_congruence.ll");
    for budget in [100_000, 0] {
        let mut m = llvm_parse::parse_module(INPUT).unwrap();
        let f = function(&m, "compare_words");
        llvm_passes::run_lsr_pipeline(
            &mut m,
            f,
            llvm_passes::x86_default_data_layout(),
            &llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy::default(),
            llparse::llvm_analysis::lsr_selection::SelectionOptions { max_states: budget },
        )
        .unwrap();
        let phis = m
            .function(f)
            .unwrap()
            .blocks()
            .iter()
            .flat_map(|&b| m.block(b).unwrap().instructions())
            .filter(|&&id| m.instruction(id).unwrap().opcode == llparse::llvm_ir::Opcode::Phi)
            .count();
        if budget != 0 {
            assert!(phis <= 2, "budget={budget}: {phis} PHIs");
        }
        let mut text = llparse::llvm_print::print_module(&m).unwrap();
        text.push_str(&INPUT.replace("@compare_words", "@original_compare_words"));
        text.push_str("@a = global [128 x i16] zeroinitializer\n@b = global [128 x i16] zeroinitializer\ndefine i32 @main(){\nentry:\n");
        let mut count = 0;
        for n in [0u32, 1, 2, 3, 7, 63] {
            for delta in [0, n / 2, n.saturating_sub(1), n] {
                let index = 4 + delta;
                let expected = if n == 0 {
                    8
                } else if delta < n {
                    2 * index + 2
                } else {
                    10
                };
                text.push_str(&format!(" store i16 99,ptr getelementptr ([128 x i16],ptr @b,i64 0,i64 {index})\n %old{count}=call i64 @original_compare_words(ptr @a,ptr @b,i16 {n})\n %new{count}=call i64 @compare_words(ptr @a,ptr @b,i16 {n})\n %eq{count}=icmp eq i64 %old{count},%new{count}\n %expected{count}=icmp eq i64 %new{count},{expected}\n %ok{count}=and i1 %eq{count},%expected{count}\n %all{count}=and i1 {},%ok{count}\n store i16 0,ptr getelementptr ([128 x i16],ptr @b,i64 0,i64 {index})\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                count += 1;
            }
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn an_increment_can_share_a_safe_phi_in_the_same_value_phase() {
    const INPUT: &str = include_str!("../fixtures/lsr_increment_phase_congruence.ll");
    let mut m = llvm_parse::parse_module(INPUT).unwrap();
    let f = function(&m, "phase");
    let h = block(&m, f, "loop");
    let original = instruction(&m, f, "original");
    let shifted = instruction(&m, f, "shifted");
    let old_next = instruction(&m, f, "old_next");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert!(report.merged_increments >= 1, "{report:?}");
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    assert!(m.instruction(original).is_err());
    assert!(m.instruction(old_next).is_err());
    assert!(m.instruction(shifted).is_ok());
    let mut text = llparse::llvm_print::print_module(&m).unwrap();
    text.push_str(&INPUT.replace("@phase(", "@original_phase("));
    text.push_str("define i32 @main(){\nentry:\n");
    let mut count = 0;
    for seed in [-128i32, -64, -1, 0, 1, 63, 95, 126] {
        for trips in [1, 2, 3, 7, 16, 32] {
            if seed + trips > 127 {
                continue;
            }
            let expected = (2 * (seed + trips)) as i8;
            text.push_str(&format!(" %old{count}=call i8 @original_phase(i8 {seed},i8 {trips})\n %new{count}=call i8 @phase(i8 {seed},i8 {trips})\n %same{count}=icmp eq i8 %old{count},%new{count}\n %expected{count}=icmp eq i8 %new{count},{expected}\n %ok{count}=and i1 %same{count},%expected{count}\n %all{count}=and i1 {},%ok{count}\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
            count += 1;
        }
    }
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn increment_phase_sharing_rejects_stronger_promises_and_canceled_dependencies() {
    const INPUT: &str = include_str!("../fixtures/lsr_increment_phase_congruence.ll");
    let with_taint = INPUT.replace("i8 %trips)", "i8 %trips, i8 %taint)");
    for guarded in [
        INPUT.replace("%start = add i8", "%start = add nsw i8"),
        INPUT.replace("%new_next = add i8", "%new_next = add nsw i8"),
        INPUT.replace("%start = add i8 %seed, 1", "%start = add i8 %seed, 2"),
        INPUT.replace("%new_next = add i8 %shifted, 1", "%new_next = add i8 %shifted, 2"),
        with_taint.replace("%start = add i8 %seed, 1", "%cancel = mul i8 %taint, 0\n %base = add i8 %seed, 1\n %start = add i8 %base, %cancel"),
        with_taint.replace("%start = add i8 %seed, 1", "%cancel = mul i8 %taint, 0\n %stride = add i8 %cancel, 1\n %start = add i8 %seed, 1").replace("%new_next = add i8 %shifted, 1", "%new_next = add i8 %shifted, %stride"),
    ] {
        let mut m=llvm_parse::parse_module(&guarded).unwrap();
        let f=function(&m,"phase");
        let h=block(&m,f,"loop");
        let before=llparse::llvm_print::print_module(&m).unwrap();
        let report=llvm_passes::replace_congruent_ivs(&mut m,h,llvm_passes::x86_default_data_layout()).unwrap();
        assert!(!report.changed(),"{guarded}: {report:?}");
        assert_eq!(llparse::llvm_print::print_module(&m).unwrap(),before);
        llvm_check(&before,false);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn lookahead_addresses_and_callback_traces_share_the_original_increment_phase() {
    use llparse::llvm_analysis::{
        lsr_policy::X86StrengthReductionPolicy, lsr_selection::SelectionOptions,
    };
    const INPUT: &str = include_str!("../fixtures/lsr_phase_lookahead.ll");
    for max_states in [0, 100_000] {
        let mut m = llvm_parse::parse_module(INPUT).unwrap();
        let f = function(&m, "walk");
        let report = llvm_passes::run_lsr_pipeline(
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
            .filter(|&&id| m.instruction(id).unwrap().opcode == llparse::llvm_ir::Opcode::Phi)
            .count();
        if max_states != 0 {
            assert_eq!(phis, 1, "{report:?}");
            assert!(report.loops.iter().any(|r| {
                r.congruent_ivs
                    .as_ref()
                    .is_some_and(|r| r.merged_increments > 0)
            }));
        }
        let declaration = "declare void @consume(i64)\n";
        let mut text = llparse::llvm_print::print_module(&m)
            .unwrap()
            .replace(declaration, "");
        text.push_str(
            &INPUT
                .replace(declaration, "")
                .replace("@walk(", "@original_walk("),
        );
        text.push_str("@trace=global i64 0\n@call_count=global i64 0\ndefine void @consume(i64 %value){\n %count=load i64,ptr @call_count\n %count_next=add i64 %count,1\n store i64 %count_next,ptr @call_count\n %old=load i64,ptr @trace\n %scaled=mul i64 %old,131\n %new=add i64 %scaled,%value\n store i64 %new,ptr @trace\n ret void\n}\n");
        let mut cases = Vec::new();
        for count in [i64::MIN, -1, 0, 1, 2, 3, 7, 16, 31, 64] {
            for stop in [0usize, 1, 2, 3, 7, 31, 63] {
                let mut values: Vec<u64> = (0..64).map(|i| i * 17 + 3).collect();
                values[stop] = 0;
                let mut trace = 0u64;
                let mut call_count = 0u64;
                let mut result = 1;
                if count > 1 {
                    let mut i = 1;
                    loop {
                        trace = trace.wrapping_mul(131).wrapping_add(values[i]);
                        call_count += 1;
                        result = i + 1;
                        if result >= count as usize || values[result] == 0 {
                            break;
                        }
                        i = result;
                    }
                }
                let index = cases.len();
                let constants = values
                    .iter()
                    .map(|n| format!("i64 {n}"))
                    .collect::<Vec<_>>()
                    .join(",");
                text.push_str(&format!(
                    "@table{index}=global [64 x i64] [{constants}],align 8\n"
                ));
                cases.push((count, result, trace, call_count));
            }
        }
        text.push_str("define i32 @main(){\nentry:\n");
        for (index, (count, expected, trace, calls)) in cases.iter().enumerate() {
            text.push_str(&format!(" store i64 0,ptr @trace\n store i64 0,ptr @call_count\n %old{index}=call i64 @original_walk(ptr @table{index},i64 {count})\n %oldtrace{index}=load i64,ptr @trace\n %oldcount{index}=load i64,ptr @call_count\n store i64 0,ptr @trace\n store i64 0,ptr @call_count\n %new{index}=call i64 @walk(ptr @table{index},i64 {count})\n %newtrace{index}=load i64,ptr @trace\n %newcount{index}=load i64,ptr @call_count\n %counts{index}=icmp eq i64 %oldcount{index},%newcount{index}\n %count_expected{index}=icmp eq i64 %newcount{index},{calls}\n %lengths{index}=and i1 %counts{index},%count_expected{index}\n %same{index}=icmp eq i64 %old{index},%new{index}\n %expected{index}=icmp eq i64 %new{index},{expected}\n %traces{index}=icmp eq i64 %oldtrace{index},%newtrace{index}\n %trace_expected{index}=icmp eq i64 %newtrace{index},{trace}\n %returns{index}=and i1 %same{index},%expected{index}\n %calls{index}=and i1 %traces{index},%trace_expected{index}\n %events{index}=and i1 %calls{index},%lengths{index}\n %ok{index}=and i1 %returns{index},%events{index}\n %all{index}=and i1 {},%ok{index}\n",if index==0 {"true".into()} else {format!("%all{}",index-1)}));
        }
        text.push_str(&format!(
            " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
            cases.len() - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn a_current_read_can_share_an_available_safe_increment() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let mut m = llvm_parse::parse_module(INPUT).unwrap();
    let f = function(&m, "phase");
    let h = block(&m, f, "loop");
    let shifted = instruction(&m, f, "shifted");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(report.merged_phis, 1, "{report:?}");
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    assert!(m.instruction(shifted).is_err());
    let compare = m.instruction(instruction(&m, f, "compare")).unwrap();
    let current_next = m
        .instruction(instruction(&m, f, "current_next"))
        .unwrap()
        .result;
    assert_eq!(
        m.operand(compare.operands()[0]).unwrap().value,
        current_next
    );
    m.verify().unwrap();
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn a_shifted_current_read_can_share_a_plain_increment_hoisted_from_the_latch() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let late = INPUT
        .replace("  %current_next = add i8 %current, -1\n", "")
        .replace(
            "  %turn_next =",
            "  %current_next = add i8 %current, -1\n  %turn_next =",
        );
    let header_read = INPUT.replace(
        "%seen = add i8 %current, 5",
        "%head = add i8 %shifted, 5\n  %seen = add i8 %current, %head",
    );
    let exit_read = INPUT.replace(
        "ret i8 %seen",
        "%answer = add i8 %seen, %shifted\n  ret i8 %answer",
    );
    for input in [&late, &header_read, &exit_read] {
        let mut m = llvm_parse::parse_module(input).unwrap();
        let f = function(&m, "phase");
        let h = block(&m, f, "loop");
        let shifted = instruction(&m, f, "shifted");
        let source = instruction(&m, f, "current_next");
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert_eq!(report.merged_phis, 1, "{report:?}");
        assert_eq!(report.moved_increments, 1, "{report:?}");
        assert_eq!(m.instruction(source).unwrap().parent, h);
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        assert!(m.instruction(shifted).is_err());
        let before = llparse::llvm_print::print_module(&m).unwrap();
        assert!(
            !llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap()
                .changed()
        );
        assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
        llvm_check(&before, false);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn current_increment_reuse_rejects_poison_dependencies_attachments_and_dead_sources() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let flagged_initial = INPUT
        .replace(
            "  %start =",
            "  %source_start = add nsw i8 %seed, 0\n  %start =",
        )
        .replace("[%seed, %entry]", "[%source_start, %entry]");
    let tainted_initial = INPUT
        .replace("i1 %early)", "i1 %early, i8 %taint)")
        .replace(
            "  %start =",
            "  %cancel = mul i8 %taint, 0\n  %source_start = add i8 %seed, %cancel\n  %start =",
        )
        .replace("[%seed, %entry]", "[%source_start, %entry]");
    let symbolic = INPUT
        .replace("i1 %early)", "i1 %early, i8 %step)")
        .replace("%start = add i8 %seed, -1", "%start = add i8 %seed, %step")
        .replace(
            "%current_next = add i8 %current, -1",
            "%current_next = add i8 %current, %step",
        )
        .replace(
            "%shifted_next = add i8 %shifted, -1",
            "%shifted_next = add i8 %shifted, %step",
        );
    let unavailable = INPUT
        .replace("  %current_next = add i8 %current, -1\n", "")
        .replace(
            "  %turn_next =",
            "  %current_next = add i8 %current, -1\n  %turn_next =",
        );
    let cases = [
        INPUT.replace("%current_next = add i8", "%current_next = add nsw i8"),
        INPUT.replace("%current_next = add i8", "%current_next = add nuw i8"),
        flagged_initial,
        tainted_initial,
        symbolic,
        unavailable.replace("%current_next = add i8", "%current_next = add nuw i8"),
        unavailable.replace("%current_next = add i8", "%current_next = add nsw i8"),
        unavailable.replace("%current, -1\n", "%current, -1, !annotation !0\n")
            + "\n!0 = !{!\"keep\"}\n",
        INPUT.replace("%start = add i8 %seed, -1", "%start = add i8 %seed, -2"),
        INPUT.replace("%seen = add i8 %current, 5", "%seen = add i8 7, 5"),
    ];
    for (index, input) in cases.iter().enumerate() {
        let mut m = llvm_parse::parse_module(input).unwrap();
        let f = function(&m, "phase");
        let h = block(&m, f, "loop");
        let before = llparse::llvm_print::print_module(&m).unwrap();
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert!(!report.changed(), "case {index}: {report:?}\n{input}");
        assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
        llvm_check(&before, false);
    }
}

#[test]
fn unavailable_current_increment_reuse_keeps_debug_uses_in_place() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let source = INPUT
        .replace("i1 %early) {", "i1 %early) !dbg !5 {")
        .replace("  %seen = add i8 %current, 5", "  #dbg_value(i8 %shifted, !10, !DIExpression(), !7)\n  %head = add i8 %shifted, 5\n  %seen = add i8 %current, %head");
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 8")
        .replace("name: \"scale\"", "name: \"phase\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "phase");
    let h = block(&m, f, "loop");
    let before = llparse::llvm_print::print_module(&m).unwrap();
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert!(!report.changed(), "{report:?}");
    assert_eq!(llparse::llvm_print::print_module(&m).unwrap(), before);
    llvm_check(&before, false);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn current_increment_reuse_executes_with_wrapping_early_exits_and_signed_tests() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let late = INPUT
        .replace("  %current_next = add i8 %current, -1\n", "")
        .replace(
            "  %turn_next =",
            "  %current_next = add i8 %current, -1\n  %turn_next =",
        );
    let header_read = INPUT.replace(
        "%seen = add i8 %current, 5",
        "%head = add i8 %shifted, 5\n  %seen = add i8 %current, %head",
    );
    let exit_read = INPUT.replace(
        "ret i8 %seen",
        "%answer = add i8 %seen, %shifted\n  ret i8 %answer",
    );
    let positive_step = late.replace(", -1", ", 8");
    for (kind, input) in [INPUT, &late, &header_read, &exit_read, &positive_step]
        .into_iter()
        .enumerate()
    {
        let mut m = llvm_parse::parse_module(input).unwrap();
        let f = function(&m, "phase");
        let h = block(&m, f, "loop");
        let report =
            llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
                .unwrap();
        assert_eq!(report.merged_phis, 1, "{kind}: {report:?}");
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        let mut text = llparse::llvm_print::print_module(&m).unwrap();
        text.push_str(&input.replace("@phase(", "@original_phase("));
        let mut cases = vec![];
        for raw in 0..=255u8 {
            let seed = raw as i8;
            for bound in [i8::MIN, -1, 0, i8::MAX] {
                for trips in [1u8, 2, 7, 32] {
                    for early in [false, true] {
                        let mut current = seed;
                        let mut count = 0u8;
                        let expected = loop {
                            let shifted = current.wrapping_add(if kind == 4 { 8 } else { -1 });
                            let seen = if kind == 2 {
                                current.wrapping_add(shifted.wrapping_add(5))
                            } else {
                                current.wrapping_add(5)
                            };
                            let answer = if kind == 3 {
                                seen.wrapping_add(shifted)
                            } else {
                                seen
                            };
                            count += 1;
                            if early {
                                break answer;
                            }
                            let compared = shifted;
                            if compared <= bound || count == trips {
                                break answer;
                            }
                            current = compared;
                        };
                        cases.push(format!("{{i8,i8,i8,i1,i8}} {{i8 {seed},i8 {bound},i8 {trips},i1 {early},i8 {expected}}}"));
                    }
                }
            }
        }
        let table = format!("[{} x {{i8,i8,i8,i1,i8}}]", cases.len());
        text.push_str(&format!(
            "\n@cases = constant {table} [{}]\n",
            cases.join(",\n")
        ));
        text.push_str(&format!(
            r#"
define i32 @main() {{
entry: br label %loop
loop:
 %index = phi i64 [0,%entry],[%next,%loop]
 %all = phi i1 [true,%entry],[%ok,%loop]
 %row = getelementptr {table}, ptr @cases, i64 0, i64 %index
 %seed = load i8, ptr %row
 %b = getelementptr {{i8,i8,i8,i1,i8}}, ptr %row, i64 0, i32 1
 %bound = load i8, ptr %b
 %t = getelementptr {{i8,i8,i8,i1,i8}}, ptr %row, i64 0, i32 2
 %trips = load i8, ptr %t
 %e = getelementptr {{i8,i8,i8,i1,i8}}, ptr %row, i64 0, i32 3
 %early = load i1, ptr %e
 %x = getelementptr {{i8,i8,i8,i1,i8}}, ptr %row, i64 0, i32 4
 %expected = load i8, ptr %x
 %old = call i8 @original_phase(i8 %seed,i8 %bound,i8 %trips,i1 %early)
 %new = call i8 @phase(i8 %seed,i8 %bound,i8 %trips,i1 %early)
 %a = icmp eq i8 %old,%expected
 %b_ok = icmp eq i8 %new,%expected
 %same = and i1 %a,%b_ok
 %ok = and i1 %all,%same
 %next = add i64 %index,1
 %done = icmp eq i64 %next,{}
 br i1 %done,label %exit,label %loop
exit:
 %status = select i1 %ok,i32 0,i32 1
 ret i32 %status
}}
"#,
            cases.len()
        ));
        llvm_check(&text, true);
    }
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn a_hoisted_plain_update_does_not_consume_poison_on_a_bypass() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let input = INPUT
        .replace("  %current_next = add i8 %current, -1\n", "")
        .replace(
            "  %turn_next =",
            "  %current_next = add i8 %current, -1\n  %turn_next =",
        )
        .replace(
            "  ret i8 %seen",
            "  %result = phi i8 [0, %loop], [%seen, %latch]\n  ret i8 %result",
        );
    let mut m = llvm_parse::parse_module(&input).unwrap();
    let f = function(&m, "phase");
    let h = block(&m, f, "loop");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!((report.merged_phis, report.moved_increments), (1, 1));
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    let text = llparse::llvm_print::print_module(&m).unwrap()
        + &input.replace("@phase(", "@original_phase(")
        + "\ndefine i32 @main() {\nentry:\n %a = call i8 @phase(i8 poison, i8 poison, i8 poison, i1 true)\n %b = call i8 @original_phase(i8 poison, i8 poison, i8 poison, i1 true)\n %x = icmp eq i8 %a, 0\n %y = icmp eq i8 %b, 0\n %both = and i1 %x, %y\n %status = select i1 %both, i32 0, i32 1\n ret i32 %status\n}\n";
    llvm_check(&text, true);
}

#[test]
#[ignore = "Pins an optimization Rust added beyond Python (or provisional costs) that was removed for Python parity"]
fn current_increment_reuse_rebuilds_proofs_after_independent_replacements() {
    const INPUT: &str = include_str!("../fixtures/lsr_current_increment_reuse.ll");
    let input = INPUT
        .replace("i1 %early)", "i1 %early, i8 %seed2)")
        .replace("  %start =", "  %start2 = add i8 %seed2, -1\n  %start =")
        .replace("  %turn = phi", "  %current2 = phi i8 [%seed2, %entry], [%current_next2, %latch]\n  %shifted2 = phi i8 [%start2, %entry], [%shifted_next2, %latch]\n  %turn = phi")
        .replace("%seen = add i8 %current, 5", "%seen = add i8 %current, %current2")
        .replace("  %compare =", "  %current_next2 = add i8 %current2, -1\n  %shifted_next2 = add i8 %shifted2, -1\n  %combined = add i8 %shifted, %shifted2\n  %compare =")
        .replace("icmp sgt i8 %shifted, %bound", "icmp sgt i8 %combined, %bound");
    let mut m = llvm_parse::parse_module(&input).unwrap();
    let f = function(&m, "phase");
    let h = block(&m, f, "loop");
    let first = instruction(&m, f, "shifted");
    let second = instruction(&m, f, "shifted2");
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(report.merged_phis, 2, "{report:?}");
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    assert!(m.instruction(first).is_err() && m.instruction(second).is_err());
    m.verify().unwrap();
    let report =
        llvm_passes::replace_congruent_ivs(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert!(!report.changed(), "{report:?}");
    llvm_check(&llparse::llvm_print::print_module(&m).unwrap(), false);
}

#[test]
fn the_pipeline_reuses_a_current_read_after_retiring_old_uses() {
    const INPUT: &str = include_str!("../fixtures/lsr_nested_current_increment.ll");
    const PYTHON: &str = include_str!("../fixtures/lsr_nested_current_increment.python.ll");
    let mut m = llvm_parse::parse_module(INPUT).unwrap();
    let f = function(&m, "walk");
    let h = block(&m, f, "loop");
    let report = llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    let phis = m
        .block(h)
        .unwrap()
        .instructions()
        .iter()
        .filter(|&&id| m.instruction(id).unwrap().opcode == llparse::llvm_ir::Opcode::Phi)
        .count();
    assert_eq!(phis, 1, "{report:?}");
    m.verify().unwrap();
    let mut text = llparse::llvm_print::print_module(&m).unwrap();
    text.push_str(&INPUT.replace("@walk(", "@original_walk("));
    text.push_str(&PYTHON.replace("@walk(", "@python_walk("));
    text.push_str(&format!(
        "\n@table = constant [64 x double] [{}]\n",
        (0..64)
            .map(|i| format!("double {i}.0"))
            .collect::<Vec<_>>()
            .join(",")
    ));
    text.push_str("define i32 @main(){\nentry:\n");
    let mut count = 0;
    for start in [1u64, 2, 7, 16, 31] {
        for trips in 1..=start.min(4) {
            for bound in [0u64, 1, 3, 16, 31] {
                for threshold in [-1i64, 0, 4, 16, 100] {
                    let mut expected = 0;
                    for turn in 0..trips {
                        let mut index = start - turn;
                        loop {
                            expected = index;
                            if threshold < index as i64 || index <= bound {
                                break;
                            }
                            index -= 1;
                        }
                    }
                    text.push_str(&format!(" %old{count}=call double @original_walk(ptr @table,i64 {start},i64 {bound},double {threshold}.0,i64 {trips})\n %new{count}=call double @walk(ptr @table,i64 {start},i64 {bound},double {threshold}.0,i64 {trips})\n %python{count}=call double @python_walk(ptr @table,i64 {start},i64 {bound},double {threshold}.0,i64 {trips})\n %a{count}=fcmp oeq double %old{count},{expected}.0\n %b{count}=fcmp oeq double %new{count},{expected}.0\n %c{count}=fcmp oeq double %python{count},{expected}.0\n %both{count}=and i1 %a{count},%b{count}\n %ok{count}=and i1 %both{count},%c{count}\n %all{count}=and i1 {},%ok{count}\n", if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
    }
    assert_eq!(count, 375);
    text.push_str(&format!(
        " %status=select i1 %all{},i32 0,i32 1\n ret i32 %status\n}}\n",
        count - 1
    ));
    llvm_check(&text, true);
}
