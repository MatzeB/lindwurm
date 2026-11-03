use llparse::llvm_ir::{BlockId, FunctionId, InstructionId, Module, Opcode};
use llparse::{llvm_parse, llvm_passes, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_exit_values.ll");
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
fn expected(name: &str) -> usize {
    match name {
        "update"
        | "current"
        | "decrement"
        | "commuted"
        | "flagged"
        | "dead_user"
        | "pointer"
        | "pointer_count"
        | "outside_predecessor" => 1,
        "multiple_phis" | "multiple_edges" => 2,
        _ => 0,
    }
}
#[test]
fn exit_rewrites_preserve_phi_edges_and_retire_only_otherwise_dead_counter_pairs() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let cases: Vec<_> = m
        .functions()
        .filter(|(_, f)| m.name(f.value).unwrap() != Some("observe"))
        .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
        .collect();
    for (f, name) in cases {
        let header = block(&m, f, "loop");
        let old_phi = instruction(&m, f, "j");
        let old_update = instruction(&m, f, "j.next");
        let phi = instruction(&m, f, "answer");
        let slots = m.instruction(phi).unwrap().operands().to_vec();
        let predecessors: Vec<_> = m
            .instruction(phi)
            .unwrap()
            .phi_incomings()
            .unwrap()
            .map(|pair| (pair.predecessor, m.operand(pair.predecessor).unwrap().value))
            .collect();
        let before = llvm_print::print_module(&m).unwrap();
        let report = llvm_passes::rewrite_lsr_exit_values(
            &mut m,
            header,
            llvm_passes::x86_default_data_layout(),
        )
        .unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_eq!(report.rewritten_slots, expected(&name), "{name}");
        assert_eq!(m.instruction(phi).unwrap().opcode, Opcode::Phi);
        assert_eq!(m.instruction(phi).unwrap().operands(), slots);
        for (slot, value) in predecessors {
            assert_eq!(m.operand(slot).unwrap().value, value);
        }
        assert_eq!(report.changed(), expected(&name) != 0);
        if expected(&name) == 0 {
            assert_eq!(llvm_print::print_module(&m).unwrap(), before, "{name}");
        }
        assert!(m.instruction(old_phi).is_ok()); // DCE belongs to the caller.
        llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
        assert_eq!(
            m.instruction(old_phi).is_err(),
            expected(&name) != 0,
            "{name}"
        );
        assert_eq!(
            m.instruction(old_update).is_err(),
            expected(&name) != 0,
            "{name}"
        );
        assert!(
            !llvm_passes::rewrite_lsr_exit_values(
                &mut m,
                header,
                llvm_passes::x86_default_data_layout()
            )
            .unwrap()
            .changed()
        );
        m.verify().unwrap();
    }
    let text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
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
        "llparse-exit-values-{}-{}.ll",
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
fn modular_exit_residues_execute_like_original_including_wraps_multiple_edges_and_pointer_offsets()
{
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let cases: Vec<_> = m
            .functions()
            .filter(|(_, f)| m.name(f.value).unwrap() != Some("observe"))
            .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
            .collect();
        for (f, name) in &cases {
            let header = block(&m, *f, "loop");
            if pipeline {
                llvm_passes::x86_strength_reduce(&mut m, *f)
                    .unwrap_or_else(|e| panic!("{name}: {e}"));
            } else {
                llvm_passes::rewrite_lsr_exit_values(
                    &mut m,
                    header,
                    llvm_passes::x86_default_data_layout(),
                )
                .unwrap();
                llvm_passes::eliminate_dead_code(&mut m, *f).unwrap();
            }
        }
        let mut text = llvm_print::print_module(&m).unwrap();
        text.push_str(&SOURCE.replace("@", "@original_"));
        text.push_str("\ndefine i32 @main(){\nentry:\n");
        let mut count = 0;
        let mut check = |name: &str, result: &str, arguments: String| {
            text.push_str(&format!(" %old{count} = call {result} @original_{name}({arguments})\n %new{count} = call {result} @{name}({arguments})\n %ok{count} = icmp eq {result} %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n",if count==0{"true".into()}else{format!("%all{}",count-1)}));
            count += 1;
        };
        for (_, name) in &cases {
            match name.as_str() {
                "pointer" | "pointer_count" => {
                    for n in 1..=16 {
                        check(
                            name,
                            if name == "pointer" { "ptr" } else { "i64" },
                            format!("ptr null, i64 {n}"),
                        );
                    }
                }
                "multiple_edges" => {
                    for n in 0..8 {
                        for m in 1..=8 {
                            check(name, "i8", format!("i8 {n}, i8 {m}"));
                        }
                    }
                }
                "outside_predecessor" => {
                    for n in 0..=255 {
                        for take in [false, true] {
                            check(name, "i8", format!("i8 {n}, i1 {take}"));
                        }
                    }
                    check(name, "i8", "i8 poison, i1 false".into());
                }
                "nonunit" => {
                    for n in (2..=254).step_by(2) {
                        check(name, "i8", format!("i8 {n}"));
                    }
                }
                "width_mismatch" => {
                    for n in 0..=255 {
                        check(name, "i16", format!("i8 {n}"));
                    }
                }
                "flagged" => {
                    for n in 1..=40 {
                        check(name, "i8", format!("i8 {n}"));
                    }
                }
                _ => {
                    for n in 0..=255 {
                        check(name, "i8", format!("i8 {n}"));
                    }
                }
            }
        }
        assert_eq!(count, 3336);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn one_unprovable_exit_keeps_the_whole_counter_group_unchanged() {
    let source = SOURCE
        .split("define i8 @multiple_edges")
        .nth(1)
        .unwrap()
        .split("define i8 @outside_predecessor")
        .next()
        .unwrap();
    let source = ("define i8 @multiple_edges".to_owned() + source)
        .replace("%early = icmp eq i8 %i, %n", "%early = icmp ult i8 %i, %n");
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "multiple_edges");
    let header = block(&m, f, "loop");
    let before = format!("{m:?}");
    assert!(
        !llvm_passes::rewrite_lsr_exit_values(
            &mut m,
            header,
            llvm_passes::x86_default_data_layout()
        )
        .unwrap()
        .changed()
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn unprepared_entries_decline_and_invalid_headers_keep_their_typed_cause() {
    let source = "define i8 @f(i8 %n, i1 %take) {\nentry:\n br i1 %take, label %loop, label %exit\nloop:\n %i = phi i8 [0, %entry], [%i.next, %loop]\n %j = phi i8 [7, %entry], [%j.next, %loop]\n %i.next = add i8 %i, 1\n %j.next = add i8 %j, 3\n %stop = icmp eq i8 %i.next, %n\n br i1 %stop, label %exit, label %loop\nexit:\n %answer = phi i8 [%j.next, %loop], [42, %entry]\n ret i8 %answer\n}\n";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let before = format!("{m:?}");
    assert!(
        !llvm_passes::rewrite_lsr_exit_values(
            &mut m,
            header,
            llvm_passes::x86_default_data_layout()
        )
        .unwrap()
        .changed()
    );
    assert_eq!(format!("{m:?}"), before);
    let entry = block(&m, f, "entry");
    let error =
        llvm_passes::rewrite_lsr_exit_values(&mut m, entry, llvm_passes::x86_default_data_layout())
            .unwrap_err();
    assert!(
        matches!(error,llvm_passes::ExitValueError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(b)) if b==entry)
    );
    assert!(matches!(
        llvm_passes::StrengthReduceError::from(error),
        llvm_passes::StrengthReduceError::ExitValues(_)
    ));
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn arbitrary_width_exit_expressions_remain_native_and_roundtrip() {
    let source = SOURCE
        .split("define i8 @update")
        .nth(1)
        .unwrap()
        .split("define i8 @current")
        .next()
        .unwrap();
    let mut m =
        llvm_parse::parse_module(&("define i8 @update".to_owned() + source).replace("i8", "i257"))
            .unwrap();
    let f = function(&m, "update");
    let header = block(&m, f, "loop");
    let report = llvm_passes::rewrite_lsr_exit_values(
        &mut m,
        header,
        llvm_passes::x86_default_data_layout(),
    )
    .unwrap();
    assert_eq!(report.rewritten_slots, 1);
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    let text = llvm_print::print_module(&m).unwrap();
    assert!(text.contains("mul i257 %n, 3"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    llvm_check(&text, false);
}

#[test]
fn dead_counter_debug_operands_survive_rewriting_and_are_salvaged_by_normal_dce() {
    let source = SOURCE
        .split("define i8 @update")
        .nth(1)
        .unwrap()
        .split("define i8 @current")
        .next()
        .unwrap();
    let source = ("define i8 @update".to_owned() + source)
        .replace("@update(i8 %n) {", "@update(i8 %n) !dbg !5 {")
        .replace(
            "  %j.next = add",
            "  #dbg_value(i8 %j, !10, !DIExpression(), !7)\n  %j.next = add",
        );
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 8")
        .replace("name: \"scale\"", "name: \"update\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "update");
    let header = block(&m, f, "loop");
    let phi = instruction(&m, f, "j");
    let value = m.instruction(phi).unwrap().result.unwrap();
    let slots: Vec<_> = m
        .value_uses(value)
        .unwrap()
        .into_iter()
        .filter(|u| {
            matches!(
                u.owner,
                llparse::llvm_ir::OperandOwner::DebugRecord(_)
                    | llparse::llvm_ir::OperandOwner::MetadataAsValue(_)
            )
        })
        .collect();
    assert_eq!(slots.len(), 1);
    assert_eq!(
        llvm_passes::rewrite_lsr_exit_values(
            &mut m,
            header,
            llvm_passes::x86_default_data_layout()
        )
        .unwrap()
        .rewritten_slots,
        1
    );
    assert_eq!(m.operand(slots[0].operand).unwrap().value, Some(value));
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    assert!(m.instruction(phi).is_err());
    let slot = m.operand(slots[0].operand).unwrap();
    assert_eq!(slot.owner, slots[0].owner);
    assert_eq!(
        m.value(slot.value.unwrap()).unwrap().constant,
        Some(llparse::llvm_ir::Constant::Undef)
    );
    llvm_check(&llvm_print::print_module(&m).unwrap(), false);
}

#[test]
fn multiple_exit_blocks_are_declined_before_any_assignments() {
    let source = "define i8 @f(i8 %n, i8 %m){\nentry:\n br label %loop\nloop:\n %i = phi i8 [0, %entry], [%i.next, %latch]\n %j = phi i8 [7, %entry], [%j.next, %latch]\n %j.next = add i8 %j, 3\n %early = icmp eq i8 %i, %n\n br i1 %early, label %first, label %latch\nlatch:\n %i.next = add i8 %i, 1\n %late = icmp ne i8 %i.next, %m\n br i1 %late, label %loop, label %second\nfirst:\n %a = phi i8 [%j, %loop]\n ret i8 %a\nsecond:\n %b = phi i8 [%j.next, %latch]\n ret i8 %b\n}\n";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let header = block(&m, f, "loop");
    let before = format!("{m:?}");
    assert!(
        !llvm_passes::rewrite_lsr_exit_values(
            &mut m,
            header,
            llvm_passes::x86_default_data_layout()
        )
        .unwrap()
        .changed()
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn nonintegral_pointer_counts_and_results_are_not_integer_modular_proofs() {
    for (name, prefix, suffix) in [
        (
            "pointer",
            "define ptr @pointer",
            "define i64 @pointer_count",
        ),
        ("pointer_count", "define i64 @pointer_count", "\0"),
    ] {
        let body = SOURCE
            .split(prefix)
            .nth(1)
            .unwrap()
            .split(suffix)
            .next()
            .unwrap();
        let source = (prefix.to_owned() + body)
            .replace("ptr", "ptr addrspace(1)")
            .replace("getelementptr addrspace(1)", "getelementptr");
        let mut m = llvm_parse::parse_module(
            &("target datalayout = \"e-p1:64:64-ni:1\"\n".to_owned() + &source),
        )
        .unwrap();
        let f = function(&m, name);
        let header = block(&m, f, "loop");
        let layout = llparse::llvm_ir::DataLayout::for_module_with_default(
            &m,
            llvm_passes::x86_default_data_layout(),
        );
        let before = format!("{m:?}");
        assert!(
            !llvm_passes::rewrite_lsr_exit_values(&mut m, header, &layout)
                .unwrap()
                .changed()
        );
        assert_eq!(format!("{m:?}"), before);
        llvm_check(&llvm_print::print_module(&m).unwrap(), false);
    }
}

#[test]
fn default_pipeline_eliminates_the_unused_counter_after_lcssa_and_formula_application() {
    let source = "define i64 @f(ptr %p, i64 %n) {\nentry:\n br label %loop\nloop:\n %i = phi i64 [0, %entry], [%i.next, %loop]\n %j = phi i64 [7, %entry], [%j.next, %loop]\n %a = getelementptr i64, ptr %p, i64 %i\n store i64 %i, ptr %a\n %j.next = add i64 %j, 3\n %i.next = add i64 %i, 1\n %stop = icmp eq i64 %i.next, %n\n br i1 %stop, label %exit, label %loop\nexit:\n ret i64 %j.next\n}\n";
    let mut m = llvm_parse::parse_module(source).unwrap();
    let f = function(&m, "f");
    let j = instruction(&m, f, "j");
    let report = llvm_passes::x86_strength_reduce(&mut m, f).unwrap();
    assert!(
        report
            .loops
            .iter()
            .any(|loop_| loop_.exit_values.as_ref().is_some_and(|r| r.changed()))
    );
    assert!(m.instruction(j).is_err());
    let mut text = llvm_print::print_module(&m).unwrap();
    text.push_str(&source.replace("@f(", "@original_f("));
    text.push_str("\n@storage = global [64 x i64] zeroinitializer\ndefine i32 @main() {\nentry:\n");
    for n in 1..=16 {
        text.push_str(&format!(" %old{n} = call i64 @original_f(ptr @storage, i64 {n})\n %new{n} = call i64 @f(ptr @storage, i64 {n})\n %ok{n} = icmp eq i64 %old{n}, %new{n}\n %all{n} = and i1 {}, %ok{n}\n",if n==1{"true".into()}else{format!("%all{}",n-1)}));
    }
    text.push_str(" %status = select i1 %all16, i32 0, i32 1\n ret i32 %status\n}\n");
    llvm_check(&text, true);
}
