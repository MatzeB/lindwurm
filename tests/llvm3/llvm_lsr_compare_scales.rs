use llparse::llvm_analysis::{
    lsr_registers::Registers,
    recurrence::{Expression, LoopRecurrences, RecurrenceError, ValueRange},
};
use llparse::llvm_ir::{BlockId, FunctionId, Module, Type, ValueId};
use llparse::{llvm_parse, llvm_transform::x86_default_data_layout};
use num_bigint::BigInt;
fn function(m: &Module, name: &str) -> FunctionId {
    m.functions()
        .find(|(_, f)| m.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn header(m: &Module, f: FunctionId) -> BlockId {
    *m.function(f)
        .unwrap()
        .blocks()
        .iter()
        .find(|&&b| m.name_str(m.block(b).unwrap().value).unwrap() == Some("loop"))
        .unwrap()
}
fn value(m: &Module, f: FunctionId, name: &str) -> ValueId {
    let data = m.function(f).unwrap();
    data.arguments()
        .iter()
        .copied()
        .chain(data.blocks().iter().flat_map(|&b| {
            m.block(b)
                .unwrap()
                .instructions()
                .iter()
                .filter_map(|&i| m.instruction(i).unwrap().result)
        }))
        .find(|&v| m.name_str(v).unwrap() == Some(name))
        .unwrap()
}
fn range(low: i64, high: i64) -> Option<ValueRange> {
    Some(ValueRange {
        low: low.into(),
        high: high.into(),
    })
}
#[test]
fn complete_ranges_include_post_reads_and_signed_displacements() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    for (name, expected, post) in [
        ("bounded", range(0, 31), range(0, 32)),
        ("post_boundary", range(0, 63), range(0, 64)),
        ("countdown", range(1, 5), range(0, 5)),
    ] {
        let f = function(&m, name);
        let h = header(&m, f);
        let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
        let expression = analysis.describe(h, value(&m, f, "iv")).unwrap().unwrap();
        assert_eq!(
            analysis.expression_range(h, &expression, true, 0).unwrap(),
            expected,
            "{name}"
        );
        assert_eq!(
            analysis.expression_range(h, &expression, true, 1).unwrap(),
            post,
            "{name}"
        );
        assert_eq!(
            analysis.expression_range(h, &expression, false, 1).unwrap(),
            post,
            "{name}"
        );
    }
}
#[test]
fn compare_scaling_uses_original_bounds_and_declines_post_increment_overflow() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    for (name, allowed_even) in [
        ("collapse", &[][..]),
        ("bounded", &[2, -2, -4][..]),
        ("post_boundary", &[-2][..]),
        ("countdown", &[2, -2, 4, -4][..]),
        ("unknown", &[][..]),
    ] {
        let f = function(&m, name);
        let h = header(&m, f);
        let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
        let expression = analysis.describe(h, value(&m, f, "iv")).unwrap().unwrap();
        let mut registers = Registers::new(&mut analysis, h).unwrap();
        for factor in [0, 1, -1, 2, -2, 3, -3, 4, -4, i64::MIN] {
            let result = registers
                .scale_for_zero_compare(&expression, factor)
                .unwrap();
            let accepted = factor & 1 != 0 || allowed_even.contains(&factor);
            assert_eq!(result.is_some(), accepted, "{name} factor {factor}");
        }
    }
}
#[test]
fn odd_scales_preserve_zero_for_every_i8_bit_pattern() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    let f = function(&m, "unknown");
    let h = header(&m, f);
    let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    let argument = analysis
        .describe(h, value(&m, f, "start"))
        .unwrap()
        .unwrap();
    for factor in [i64::MIN + 1, -255, -127, -3, -1, 1, 3, 127, 255, i64::MAX] {
        assert!(
            Registers::new(&mut analysis, h)
                .unwrap()
                .scale_for_zero_compare(&argument, factor)
                .unwrap()
                .is_some()
        );
        for bits in 0..=255u8 {
            assert_eq!(bits == 0, bits.wrapping_mul(factor as u8) == 0);
        }
    }
    assert!(
        Registers::new(&mut analysis, h)
            .unwrap()
            .scale_for_zero_compare(&argument, 2)
            .unwrap()
            .is_none()
    );
}
#[test]
fn constant_proofs_are_wide_and_validate_ownership_before_shortcuts() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    let f = function(&m, "unknown");
    let h = header(&m, f);
    let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    let small = Registers::new(&mut analysis, h)
        .unwrap()
        .constant(128, BigInt::from(1) << 100)
        .unwrap();
    let large = Registers::new(&mut analysis, h)
        .unwrap()
        .constant(128, BigInt::from(1) << 126)
        .unwrap();
    assert!(
        Registers::new(&mut analysis, h)
            .unwrap()
            .scale_for_zero_compare(&small, 2)
            .unwrap()
            .is_some()
    );
    assert!(
        Registers::new(&mut analysis, h)
            .unwrap()
            .scale_for_zero_compare(&large, 2)
            .unwrap()
            .is_none()
    );
    let pointer = analysis
        .describe_any(h, value(&m, f, "pointer"))
        .unwrap()
        .unwrap();
    assert!(
        Registers::new(&mut analysis, h)
            .unwrap()
            .scale_for_zero_compare(&pointer, -1)
            .unwrap()
            .is_none()
    );
    assert!(
        analysis
            .expression_range(h, &pointer, true, 1)
            .unwrap()
            .is_none()
    );
    let malformed = Expression {
        ty: Type::Integer(64),
        ..small.clone()
    };
    assert!(matches!(
        analysis.expression_range(h, &malformed, true, 1),
        Err(RecurrenceError::Ir(_))
    ));
    let mut foreign = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    assert!(
        Registers::new(&mut foreign, h)
            .unwrap()
            .scale_for_zero_compare(&small, -1)
            .is_err()
    );
    let invalid = ValueRange {
        low: 3.into(),
        high: 2.into(),
    };
    assert!(!invalid.fits(8, true));
    assert!(!invalid.scale(-2).fits(8, true));
    assert!(!invalid.scale(0).fits(8, true));
    assert!(
        !ValueRange {
            low: 0.into(),
            high: 0.into()
        }
        .fits(0, true)
    );
    let negative = ValueRange {
        low: (-4).into(),
        high: 2.into(),
    }
    .scale(i64::MIN);
    assert_eq!(negative.low, BigInt::from(i64::MIN) * 2);
    assert_eq!(negative.high, -BigInt::from(i64::MIN) * 4);
}

use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationStage},
    lsr_fixups::group_fixups,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_uses::classify_counter_uses,
};
use llparse::llvm_transform::lsr_expand::{ApplicationPlan, ExpansionInputs, ExpressionExpander};
fn compare_plan<'a>(
    m: &'a Module,
    name: &str,
) -> (LoopRecurrences<'a>, CandidatePlan, usize, usize) {
    let f = function(m, name);
    let h = header(m, f);
    let mut analysis = LoopRecurrences::new(m, f, x86_default_data_layout()).unwrap();
    let policy = X86StrengthReductionPolicy::default();
    let raw = collect_counter_uses(&mut analysis, h).unwrap();
    let uses = classify_counter_uses(&mut analysis, h, &raw.uses).unwrap();
    let groups = group_fixups(&mut analysis, h, &uses, &policy).unwrap();
    let mut plan = CandidatePlan::new(
        &mut analysis,
        &groups,
        CandidateInputs {
            factors: vec![-4, -2, -1, 2, 3, 4],
            types: vec![],
        },
        &policy,
    )
    .unwrap();
    let index = plan
        .uses()
        .iter()
        .position(|u| {
            u.group.fixups.iter().any(|fix| {
                m.name_str(m.instruction(fix.user).unwrap().result.unwrap())
                    .unwrap()
                    == Some("test")
            })
        })
        .unwrap();
    let mut before = 0;
    while let Some(stage) = plan.generate_next(&mut analysis, &policy).unwrap() {
        if stage == GenerationStage::CompareScale {
            break;
        }
        before = plan.uses()[index].formulas().len();
    }
    (analysis, plan, index, before)
}
#[test]
fn compare_generation_requires_the_whole_equation_to_preserve_zero() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    let (mut analysis, plan, index, before) = compare_plan(&m, "collapse");
    let use_ = &plan.uses()[index];
    let h = plan.header();
    assert!(use_.formulas().len() > before);
    for formula in &use_.formulas()[before..] {
        let expression = formula.reconstruct(&mut analysis, h, 8).unwrap().unwrap();
        assert!(
            !expression.step.is_zero(),
            "collapsed comparison candidate: {formula:?}"
        );
    }
    let (mut analysis, plan, index, before) = compare_plan(&m, "bounded_compare");
    let use_ = &plan.uses()[index];
    let h = plan.header();
    assert!(use_.formulas().len() > before);
    // Each new formula is a zero-equivalent equation, not an identity for its
    // old integer value. Compare at every feasible iteration, including post.
    for formula in &use_.formulas()[before..] {
        let expression = formula.reconstruct(&mut analysis, h, 8).unwrap().unwrap();
        for iteration in 0..=16 {
            let actual = expression.start.constant().to_bigint()
                + expression.step.constant().to_bigint() * iteration
                + use_.group.min_offset;
            let original = BigInt::from(7 - iteration);
            let mask = BigInt::from(255);
            assert_eq!(
                (actual & &mask) == BigInt::from(0),
                (original & &mask) == BigInt::from(0),
                "{formula:?} iteration {iteration}"
            );
        }
    }
}
#[test]
fn every_generated_bounded_compare_candidate_executes_correctly() {
    for predicate in ["eq", "ne"] {
        let source = include_str!("../fixtures/lsr_compare_scales.ll")
            .replace("%test = icmp eq", &format!("%test = icmp {predicate}"));
        let original = llvm_parse::parse_module(&source).unwrap();
        let (_, plan, index, before) = compare_plan(&original, "bounded_compare");
        let end = plan.uses()[index].formulas().len();
        assert!(end > before);
        for position in before..end {
            let mut m = llvm_parse::parse_module(&source).unwrap();
            let f = function(&m, "bounded_compare");
            let h = header(&m, f);
            let (mut analysis, plan, index, _) = compare_plan(&m, "bounded_compare");
            let use_ = &plan.uses()[index];
            let chosen = vec![(use_.group.clone(), use_.formulas()[position].clone())];
            let application = ApplicationPlan::prepare(
                &mut analysis,
                h,
                &chosen,
                &X86StrengthReductionPolicy::default(),
            )
            .unwrap();
            let inputs = ExpansionInputs::capture(analysis).unwrap();
            ExpressionExpander::new(&mut m, f, x86_default_data_layout(), &inputs)
                .unwrap()
                .apply(&application)
                .unwrap();
            m.verify().unwrap();
            let mut text = llparse::llvm_print::print_module(&m).unwrap();
            text.push_str("\ndefine i32 @main() {\nentry:\n");
            for n in 0..=17 {
                text.push_str(&format!(" %r{n} = call i1 @bounded_compare(i8 {n})\n %ok{n} = icmp eq i1 %r{n}, {}\n %all{n} = and i1 {}, %ok{n}\n",n!=17 && ((n==8) == (predicate=="eq")),if n==0 {"true".into()} else {format!("%all{}",n-1)}));
            }
            text.push_str(" %status = select i1 %all17, i32 0, i32 1\n ret i32 %status\n}\n");
            if let Some(opt) = std::env::var_os("LLVM_OPT") {
                let path = std::env::temp_dir().join(format!(
                    "llparse-compare-scale-{}-{predicate}-{position}.ll",
                    std::process::id()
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
                let result =
                    std::process::Command::new(std::path::Path::new(&opt).with_file_name("lli"))
                        .arg(&path)
                        .output()
                        .unwrap();
                assert!(
                    result.status.success(),
                    "candidate {position}: {}",
                    String::from_utf8_lossy(&result.stderr)
                );
                std::fs::remove_file(path).unwrap();
            }
        }
        eprintln!(
            "compare {predicate}: {} candidates, {} inputs",
            end - before,
            (end - before) * 18
        );
    }
}

#[test]
fn individually_safe_register_products_do_not_certify_a_sum() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    let f = function(&m, "unknown");
    let h = header(&m, f);
    let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    let mut registers = Registers::new(&mut analysis, h).unwrap();
    let part = registers.constant(8, 32).unwrap();
    assert!(
        registers
            .scale_for_zero_compare(&part, 2)
            .unwrap()
            .is_some()
    );
    let total = registers
        .sum([&part, &part, &part, &part])
        .unwrap()
        .unwrap();
    assert!(
        registers
            .scale_for_zero_compare(&total, 2)
            .unwrap()
            .is_none()
    );
    let product = registers.multiply(&total, 2).unwrap().unwrap();
    assert!(registers.is_zero(&product).unwrap());
    assert!(!registers.is_zero(&total).unwrap());
}
#[test]
fn comparison_groups_with_offset_ranges_are_not_rescaled() {
    let m = llvm_parse::parse_module(include_str!("../fixtures/lsr_compare_scales.ll")).unwrap();
    let f = function(&m, "bounded_compare");
    let h = header(&m, f);
    let mut analysis = LoopRecurrences::new(&m, f, x86_default_data_layout()).unwrap();
    let policy = X86StrengthReductionPolicy::default();
    let raw = collect_counter_uses(&mut analysis, h).unwrap();
    let uses = classify_counter_uses(&mut analysis, h, &raw.uses).unwrap();
    let mut groups = group_fixups(&mut analysis, h, &uses, &policy).unwrap();
    let index = groups
        .groups
        .iter()
        .position(|u| {
            u.fixups.iter().any(|fix| {
                m.name_str(m.instruction(fix.user).unwrap().result.unwrap())
                    .unwrap()
                    == Some("test")
            })
        })
        .unwrap();
    // A caller may conservatively describe a wider allowed offset range than
    // the currently recorded fixups. Every recorded offset is still in range.
    groups.groups[index].max_offset = groups.groups[index].min_offset + 1;
    let mut plan = CandidatePlan::new(
        &mut analysis,
        &groups,
        CandidateInputs {
            factors: vec![-1, 2, 3, 4],
            types: vec![],
        },
        &policy,
    )
    .unwrap();
    let mut before = 0;
    while let Some(stage) = plan.generate_next(&mut analysis, &policy).unwrap() {
        if stage == GenerationStage::CompareScale {
            break;
        }
        before = plan.uses()[index].formulas().len();
    }
    assert_eq!(plan.uses()[index].formulas().len(), before);
}
