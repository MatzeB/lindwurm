use llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
use llparse::llvm_ir::{Constant, FunctionId, InstructionId, Module, Opcode, Type};
use llparse::{llvm_parse, llvm_passes, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_shadow_iv.ll");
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
fn expected(name: &str) -> bool {
    matches!(
        name,
        "unsigned"
            | "signed"
            | "decrement"
            | "unsigned_decrement"
            | "commuted"
            | "flag_proof"
            | "unsigned_flag_proof"
            | "extended"
            | "two_casts"
            | "after_loop"
    )
}
#[test]
fn shadow_counters_require_target_precision_and_nonwrapping_defined_reads() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let cases: Vec<_> = m
        .functions()
        .map(|(f, data)| (f, m.name(data.value).unwrap().unwrap().to_owned()))
        .collect();
    for (f, name) in cases {
        let h = header(&m, f);
        let original = instruction(&m, f, "converted");
        let phi = instruction(&m, f, "iv");
        let chosen = if name == "two_casts" {
            instruction(&m, f, "two")
        } else {
            original
        };
        let before = llvm_print::print_module(&m).unwrap();
        let report = llvm_passes::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_eq!(report.is_some(), expected(&name), "{name}");
        if let Some(report) = report {
            assert_eq!(report.integer_phi, phi);
            // Reverse use/layout order chooses the second cast first.
            assert_eq!(report.conversion, chosen);
            assert!(m.instruction(report.conversion).is_err());
            assert_eq!(
                m.instruction(report.shadow_phi).unwrap().opcode,
                Opcode::Phi
            );
            assert_eq!(
                m.instruction(report.shadow_increment).unwrap().opcode,
                if name.contains("decrement") {
                    Opcode::FSub
                } else {
                    Opcode::FAdd
                }
            );
            assert_eq!(
                m.instruction(report.shadow_increment)
                    .unwrap()
                    .fast_math_flags(),
                Some(Default::default())
            );
            if name == "extended" {
                let phi = m.instruction(report.shadow_phi).unwrap();
                let entry = phi
                    .phi_incomings()
                    .unwrap()
                    .find(|i| {
                        m.operand(i.predecessor)
                            .unwrap()
                            .value
                            .is_some_and(|v| m.name(v).unwrap() == Some("entry"))
                    })
                    .unwrap();
                let start = m
                    .value(m.operand(entry.value).unwrap().value.unwrap())
                    .unwrap();
                assert_eq!(start.ty, Type::X86Fp80);
                // 2^64-8, exactly represented in x87's 64-bit significand.
                assert_eq!(
                    start.constant,
                    Some(Constant::Floating(
                        (0x403e_u128 << 64) | 0xffff_ffff_ffff_fff8
                    ))
                );
            }
        } else {
            assert_eq!(llvm_print::print_module(&m).unwrap(), before, "{name}");
        }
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
        "llparse-shadow-{}-{}.ll",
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
fn shadow_and_full_pipeline_results_match_original_at_signed_and_unsigned_boundaries() {
    for pipeline in [false, true] {
        // Extended formats get native/LLVM verification separately: execution
        // here uses float/double supported by the current host JIT.
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let unsupported: Vec<_> = m
            .functions()
            .filter_map(|(f, data)| {
                matches!(
                    m.name(data.value).unwrap(),
                    Some("extended" | "quad" | "half")
                )
                .then_some(f)
            })
            .collect();
        m.erase_functions(&unsupported).unwrap();
        let original = llvm_print::print_module(&m)
            .unwrap()
            .replace("@", "@original_");
        let cases: Vec<_> = m
            .functions()
            .filter_map(|(f, data)| {
                let name = m.name(data.value).unwrap().unwrap().to_owned();
                (!matches!(name.as_str(), "extended" | "quad" | "half")).then_some((
                    f,
                    name,
                    data.return_type.clone(),
                ))
            })
            .collect();
        for (f, name, _) in &cases {
            let h = header(&m, *f);
            if pipeline {
                let report = llvm_passes::x86_strength_reduce(&mut m, *f)
                    .unwrap_or_else(|e| panic!("{name}: {e}"));
                assert_eq!(
                    report.loops.iter().any(|r| r.shadow_induction.is_some()),
                    expected(name) && name != "after_loop",
                    "{name}"
                );
            } else {
                let result = llvm_passes::reduce_shadow_induction_in_loop(
                    &mut m,
                    h,
                    llvm_passes::x86_default_data_layout(),
                    &X86StrengthReductionPolicy::default(),
                )
                .unwrap();
                assert_eq!(result.is_some(), expected(name), "{name}");
            }
        }
        let mut text = llvm_print::print_module(&m).unwrap();
        text.push_str(&original);
        // SOURCE has an attribute group; namespacing does not create a second
        // group identity, so emit its definition only once.
        text = text.replacen("attributes #0 = { strictfp }", "", 1);
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for (_, name, ty) in cases {
            let ty = match ty {
                Type::Float => "float",
                Type::Double => "double",
                _ => unreachable!(),
            };
            for n in 0..8 {
                if matches!(name.as_str(), "flag_proof" | "unsigned_flag_proof") && n > 3 {
                    continue;
                } // source nsw overflow
                text.push_str(&format!(" %old{count} = call {ty} @original_{name}(i8 {n})\n %new{count} = call {ty} @{name}(i8 {n})\n %ok{count} = fcmp oeq {ty} %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n",if count==0 {"true".into()} else {format!("%all{}",count-1)}));
                count += 1;
            }
        }
        assert_eq!(count, 104);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn multiple_casts_are_reduced_one_per_call_with_distinct_native_handles() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "two_casts");
    let h = header(&m, f);
    let mut values = vec![];
    for _ in 0..2 {
        let report = llvm_passes::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default(),
        )
        .unwrap()
        .unwrap();
        let value = m.instruction(report.shadow_phi).unwrap().result.unwrap();
        values.push(value);
    }
    assert_ne!(values[0], values[1]);
    // Debug names may coincide; native value identity and the printer's name
    // allocation remain independent.
    let text = llvm_print::print_module(&m).unwrap();
    llvm_parse::parse_module(&text).unwrap().verify().unwrap();
    let before = format!("{m:?}");
    assert!(
        llvm_passes::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_passes::x86_default_data_layout(),
            &X86StrengthReductionPolicy::default()
        )
        .unwrap()
        .is_none()
    );
    assert_eq!(format!("{m:?}"), before);
    m.verify().unwrap();
}

#[test]
fn unknown_counts_reverse_subtraction_and_nonconstant_starts_are_not_false_progressions() {
    let source = SOURCE.split("\ndefine float @signed").next().unwrap();
    for variant in [
        source.replace(
            "%stop = icmp eq i8 %count.next, %limit",
            "%stop = call i1 @again()",
        ) + "\ndeclare i1 @again()\n",
        source.replace("%next = add i8 %iv, 1", "%next = sub i8 6, %iv"),
        source.replace("%iv = phi i8 [1,", "%iv = phi i8 [%n,"),
    ] {
        let mut m = llvm_parse::parse_module(&variant).unwrap();
        let f = function(&m, "unsigned");
        let h = header(&m, f);
        let before = format!("{m:?}");
        assert!(
            llvm_passes::reduce_shadow_induction_in_loop(
                &mut m,
                h,
                llvm_passes::x86_default_data_layout(),
                &X86StrengthReductionPolicy::default()
            )
            .unwrap()
            .is_none()
        );
        assert_eq!(format!("{m:?}"), before);
    }
}

#[test]
fn debug_uses_keep_their_operand_slots_when_the_conversion_is_retired() {
    let source=SOURCE.split("\ndefine float @signed").next().unwrap().replace("@unsigned(i8 %n) {","@unsigned(i8 %n) !dbg !5 {").replace("%converted = uitofp i8 %iv to double", "%converted = uitofp i8 %iv to double\n  #dbg_value(double %converted, !10, !DIExpression(), !7)");
    let debug = include_str!("../fixtures/value_graph_rewrite.ll")
        .split("!llvm.dbg.cu")
        .nth(1)
        .unwrap()
        .replace("size: 32", "size: 64")
        .replace("DW_ATE_signed", "DW_ATE_float")
        .replace("name: \"scale\"", "name: \"unsigned\"");
    let mut m = llvm_parse::parse_module(&(source + "!llvm.dbg.cu" + &debug)).unwrap();
    let f = function(&m, "unsigned");
    let h = header(&m, f);
    let cast = instruction(&m, f, "converted");
    let value = m.instruction(cast).unwrap().result.unwrap();
    let users = m.value_uses(value).unwrap();
    assert_eq!(users.len(), 2);
    let report = llvm_passes::reduce_shadow_induction_in_loop(
        &mut m,
        h,
        llvm_passes::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap()
    .unwrap();
    let shadow = m.instruction(report.shadow_phi).unwrap().result.unwrap();
    for user in users {
        let slot = m.operand(user.operand).unwrap();
        assert_eq!(slot.value, Some(shadow));
        assert_eq!(slot.owner, user.owner);
    }
    llvm_check(&llvm_print::print_module(&m).unwrap(), false);
}

#[test]
fn invalid_headers_preserve_the_module_and_the_typed_error_cause() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "unsigned");
    let entry = m.function(f).unwrap().blocks()[0];
    let before = format!("{m:?}");
    let error = llvm_passes::reduce_shadow_induction_in_loop(
        &mut m,
        entry,
        llvm_passes::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap_err();
    assert!(
        matches!(error,llparse::llvm_passes::ShadowInductionError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(b)) if b==entry)
    );
    assert_eq!(format!("{m:?}"), before);
    let error = llvm_passes::StrengthReduceError::from(error);
    assert!(matches!(
        error,
        llvm_passes::StrengthReduceError::ShadowInduction(_)
    ));
}
