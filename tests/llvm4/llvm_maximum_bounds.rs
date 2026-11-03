use llparse::llvm_ir::{FunctionId, IcmpPredicate, InstructionId, Module, Opcode};
use llparse::{llvm_parse, llvm_passes, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_maximum_bounds.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name(f.value).unwrap() == Some(name))
        .unwrap()
        .0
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
fn header(m: &Module, f: FunctionId) -> llparse::llvm_ir::BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name(m.block(b).unwrap().value).unwrap() == Some("loop"))
        .unwrap()
}
fn expected(name: &str) -> Option<IcmpPredicate> {
    use IcmpPredicate::*;
    if name == "commuted" || name == "commuted_compare" {
        return Some(Sge);
    }
    if name.starts_with("offset_") && name != "offset_wrap" {
        return Some(if name.ends_with("_ne") { Sle } else { Sgt });
    }
    if name.starts_with('s') && !name.starts_with("shared") {
        Some(if name.ends_with("_eq") { Sge } else { Slt })
    } else if name.starts_with('u') {
        Some(if name.ends_with("_eq") { Uge } else { Ult })
    } else {
        None
    }
}
#[test]
fn maximum_bounds_rewrite_in_place_with_precise_predicates_and_idempotence() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let cases: Vec<_> = m
        .functions()
        .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
        .collect();
    let mut changed = 0;
    for (f, name) in cases {
        let h = header(&m, f);
        let compare = instruction(&m, f, "stop");
        let slots = m.instruction(compare).unwrap().operands().to_vec();
        let result = m.instruction(compare).unwrap().result;
        let old = llvm_print::print_module(&m).unwrap();
        let rewrites = llvm_passes::simplify_lsr_maximum_bounds(
            &mut m,
            h,
            llvm_passes::x86_default_data_layout(),
        )
        .unwrap();
        assert_eq!(
            rewrites.len(),
            usize::from(expected(&name).is_some()),
            "{name}"
        );
        if let Some(predicate) = expected(&name) {
            changed += 1;
            assert_eq!(rewrites[0].condition, compare);
            assert_eq!(rewrites[0].predicate, predicate, "{name}");
            assert_eq!(
                m.instruction(compare).unwrap().icmp_predicate(),
                Some(predicate)
            );
            assert_eq!(m.instruction(compare).unwrap().operands(), slots);
            assert_eq!(m.instruction(compare).unwrap().result, result);
            assert!(m.instruction(rewrites[0].select).is_err());
            assert!(
                !m.function(f)
                    .unwrap()
                    .blocks()
                    .iter()
                    .flat_map(|&b| m.block(b).unwrap().instructions())
                    .any(|&i| m.instruction(i).unwrap().opcode == Opcode::Select)
            );
        } else {
            assert_eq!(llvm_print::print_module(&m).unwrap(), old, "{name}");
        }
        assert!(
            llvm_passes::simplify_lsr_maximum_bounds(
                &mut m,
                h,
                llvm_passes::x86_default_data_layout()
            )
            .unwrap()
            .is_empty()
        );
    }
    assert_eq!(changed, 23);
    m.verify().unwrap();
    let text = llvm_print::print_module(&m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn llvm_check(text: &str) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-maximum-{}-{}.ll",
        std::process::id(),
        NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    std::fs::write(&path, text).unwrap();
    for command in [
        std::path::PathBuf::from(&opt),
        std::path::Path::new(&opt).with_file_name("lli"),
    ] {
        let mut process = std::process::Command::new(&command);
        if command.file_name().unwrap() == "opt" {
            process.args(["-passes=verify", "-disable-output"]);
        }
        let result = process.arg(&path).output().unwrap();
        assert!(
            result.status.success(),
            "{}: {:?}: {}",
            command.display(),
            result.status.code(),
            String::from_utf8_lossy(&result.stderr)
        );
    }
    std::fs::remove_file(path).unwrap();
}
#[test]
fn scalar_boundaries_execute_like_original_after_preparation_and_the_full_pipeline() {
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let cases: Vec<_> = m
            .functions()
            .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
            .filter(|(_, name)| {
                expected(name).is_some()
                    || ["wrong_edge", "bypassable", "changing_bound", "offset_wrap"]
                        .contains(&name.as_str())
            })
            .collect();
        for (f, name) in &cases {
            let h = header(&m, *f);
            if pipeline {
                let report = llvm_passes::x86_strength_reduce(&mut m, *f)
                    .unwrap_or_else(|e| panic!("{name}: {e}"));
                assert!(
                    report.loops.iter().any(|r| r
                        .exit_preparation
                        .as_ref()
                        .is_some_and(
                            |p| p.maximum_bounds().len() == usize::from(expected(name).is_some())
                        )),
                    "{name}"
                );
            } else {
                assert_eq!(
                    llvm_passes::simplify_lsr_maximum_bounds(
                        &mut m,
                        h,
                        llvm_passes::x86_default_data_layout()
                    )
                    .unwrap()
                    .len(),
                    usize::from(expected(name).is_some()),
                    "{name}"
                );
            }
        }
        m.verify().unwrap();
        let mut text = llvm_print::print_module(&m).unwrap();
        text.push_str(&SOURCE.replace("define i8 @", "define i8 @original_"));
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for (_, name) in cases {
            for n in 0..=255 {
                if name.starts_with("offset_")
                    && name != "offset_range"
                    && name != "offset_wrap"
                    && n == 127
                {
                    continue;
                } // source nsw overflow
                text.push_str(&format!(" %old{count} = call i8 @original_{name}(i8 {n})\n %new{count} = call i8 @{name}(i8 {n})\n %ok{count} = icmp eq i8 %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n", if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                count += 1;
            }
        }
        assert_eq!(count, 6908);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text);
    }
}
#[test]
fn rewrites_drop_samesign_and_stale_metadata_but_preserve_annotations_and_other_users() {
    let source=SOURCE.replace("%stop = icmp eq i8 %next, %max", "%stop = icmp samesign eq i8 %next, %max, !annotation !{!\"maximum\"}, !custom !{i32 7}").replace("  br i1 %stop, label %exit, label %loop", "  %observed = select i1 %stop, i8 1, i8 0\n  br i1 %stop, label %exit, label %loop");
    let mut m = llvm_parse::parse_module(&source).unwrap();
    let f = function(&m, "sgt_eq");
    let h = header(&m, f);
    let compare = instruction(&m, f, "stop");
    let uses = m
        .value(m.instruction(compare).unwrap().result.unwrap())
        .unwrap()
        .uses()
        .to_vec();
    let metadata: Vec<_> = m
        .instruction(compare)
        .unwrap()
        .metadata()
        .iter()
        .filter(|attachment| attachment.kind.as_bytes() == b"annotation")
        .cloned()
        .collect();
    llvm_passes::simplify_lsr_maximum_bounds(&mut m, h, llvm_passes::x86_default_data_layout())
        .unwrap();
    assert!(
        !m.instruction(compare)
            .unwrap()
            .icmp_properties()
            .unwrap()
            .samesign
    );
    assert_eq!(m.instruction(compare).unwrap().metadata(), metadata);
    assert_eq!(
        m.value(m.instruction(compare).unwrap().result.unwrap())
            .unwrap()
            .uses(),
        uses
    );
    m.verify().unwrap();
}

#[test]
fn wide_counters_and_preparation_reports_retain_native_identities() {
    let source = SOURCE.split("\ndefine i8 @sgt_ne").next().unwrap();
    for bits in [2, 64, 257] {
        let mut m = llvm_parse::parse_module(&source.replace("i8", &format!("i{bits}"))).unwrap();
        let f = function(&m, "sgt_eq");
        let h = header(&m, f);
        let stop = instruction(&m, f, "stop");
        let report = llvm_passes::prepare_lsr_exit_conditions(
            &mut m,
            h,
            llvm_passes::x86_default_data_layout(),
            &llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy::default(),
        )
        .unwrap();
        assert!(report.changed());
        assert_eq!(report.maximum_bounds().len(), 1);
        assert_eq!(report.maximum_bounds()[0].condition, stop);
        assert!(report.moved().is_empty());
        assert!(report.cloned().is_empty());
        m.verify().unwrap();
        let text = llvm_print::print_module(&m).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
            text
        );
        llvm_check(&(text + "\ndefine i32 @main() { ret i32 0 }\n"));
    }
}

#[test]
fn invalid_loop_headers_fail_before_any_graph_edits() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "sgt_eq");
    let entry = m.function(f).unwrap().blocks()[0];
    let before = format!("{m:?}");
    assert!(
        matches!(llvm_passes::simplify_lsr_maximum_bounds(&mut m, entry, llvm_passes::x86_default_data_layout()), Err(llvm_passes::ExitPreparationError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(block))) if block == entry)
    );
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn debug_references_do_not_suppress_rewriting_and_survive_until_dce() {
    let source = SOURCE
        .split("\ndefine i8 @sgt_ne")
        .next()
        .unwrap()
        .replace("@sgt_eq(i8 %n) {", "@sgt_eq(i8 %n) !dbg !5 {")
        .replace(
            "  br label %loop",
            "  #dbg_value(i8 %max, !10, !DIExpression(), !7)\n  br label %loop",
        );
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 8")
        .replace("name: \"scale\"", "name: \"sgt_eq\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "sgt_eq");
    let h = header(&m, f);
    let max = instruction(&m, f, "max");
    let value = m.instruction(max).unwrap().result.unwrap();
    assert_eq!(m.value(value).unwrap().uses().len(), 2);
    let rewritten =
        llvm_passes::simplify_lsr_maximum_bounds(&mut m, h, llvm_passes::x86_default_data_layout())
            .unwrap();
    assert_eq!(rewritten.len(), 1);
    assert!(m.instruction(max).is_ok());
    assert!(m.ordinary_uses(value).unwrap().is_empty());
    m.verify().unwrap();
    llvm_passes::eliminate_dead_code(&mut m, f).unwrap();
    assert!(m.instruction(max).is_err());
    let text = llvm_print::print_module(&m).unwrap();
    assert!(text.contains("#dbg_value(i8 undef"));
    llvm_check(&(text + "\ndefine i32 @main() { ret i32 0 }\n"));
}
