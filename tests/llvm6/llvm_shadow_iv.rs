use llparse::llvm_analysis::lsr_policy::X86StrengthReductionPolicy;
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{Constant, FunctionId, InstructionId, Module, Opcode};
use llparse::{llvm_parse, llvm_print, llvm_transform};
const SOURCE: &str = include_str!("../fixtures/lsr_shadow_iv.ll");
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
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
                .is_some_and(|v| m.name_str(v).unwrap() == Some(name))
        })
        .unwrap()
}
fn header(m: &Module, f: FunctionId) -> llparse::llvm_ir::BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some("loop"))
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
        .map(|(f, data)| (f, m.name_str(data.value).unwrap().unwrap().to_owned()))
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
        let report = llvm_transform::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_transform::x86_default_data_layout(),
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
                            .is_some_and(|v| m.name_str(v).unwrap() == Some("entry"))
                    })
                    .unwrap();
                let start = m
                    .value(m.operand(entry.value).unwrap().value.unwrap())
                    .unwrap();
                assert_eq!(start.ty, TypeRef::X86_FP80);
                // 2^64-8, exactly represented in x87's 64-bit significand.
                assert_eq!(
                    start.constant(),
                    Some(&Constant::Floating(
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
fn multiple_casts_are_reduced_one_per_call_with_distinct_native_handles() {
    let mut m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "two_casts");
    let h = header(&m, f);
    let mut values = vec![];
    for _ in 0..2 {
        let report = llvm_transform::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_transform::x86_default_data_layout(),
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
        llvm_transform::reduce_shadow_induction_in_loop(
            &mut m,
            h,
            llvm_transform::x86_default_data_layout(),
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
            llvm_transform::reduce_shadow_induction_in_loop(
                &mut m,
                h,
                llvm_transform::x86_default_data_layout(),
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
    let report = llvm_transform::reduce_shadow_induction_in_loop(
        &mut m,
        h,
        llvm_transform::x86_default_data_layout(),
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
    let error = llvm_transform::reduce_shadow_induction_in_loop(
        &mut m,
        entry,
        llvm_transform::x86_default_data_layout(),
        &X86StrengthReductionPolicy::default(),
    )
    .unwrap_err();
    assert!(
        matches!(error,llparse::llvm_transform::ShadowInductionError::Recurrence(llparse::llvm_analysis::recurrence::RecurrenceError::InvalidLoop(b)) if b==entry)
    );
    assert_eq!(format!("{m:?}"), before);
    let error = llvm_transform::StrengthReduceError::from(error);
    assert!(matches!(
        error,
        llvm_transform::StrengthReduceError::ShadowInduction(_)
    ));
}
