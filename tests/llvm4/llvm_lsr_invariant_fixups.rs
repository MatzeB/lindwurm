use llparse::hash::HashSet;
use llparse::llvm_analysis::{
    iv_users::collect_counter_uses,
    lsr_candidates::{CandidateInputs, CandidatePlan, GenerationError},
    lsr_fixups::group_fixups,
    lsr_policy::X86StrengthReductionPolicy,
    lsr_registers::Registers,
    lsr_selection::{SelectionOptions, select_formulas},
    lsr_uses::{UseKind, classify_counter_uses},
    recurrence::LoopRecurrences,
};
use llparse::llvm_ir::{BlockId, FunctionId, Module};
use llparse::llvm_transform::{
    self,
    lsr_expand::{ApplicationPlan, ExpansionInputs, ExpressionExpander},
};
use llparse::{llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/lsr_invariant_fixups.ll");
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
fn plan(analysis: &mut LoopRecurrences<'_>, h: BlockId) -> CandidatePlan {
    let policy = X86StrengthReductionPolicy::default();
    let raw = collect_counter_uses(analysis, h).unwrap();
    let uses = classify_counter_uses(analysis, h, &raw.uses).unwrap();
    let groups = group_fixups(analysis, h, &uses, &policy).unwrap();
    let inputs = CandidateInputs::collect(analysis, h, &uses).unwrap();
    CandidatePlan::new(analysis, &groups, inputs, &policy).unwrap()
}
#[test]
fn discovery_tracks_repeated_native_slots_and_classifies_phi_edges() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let before = format!("{m:?}");
    let policy = X86StrengthReductionPolicy::default();
    for (name, expected, operand, outside) in [
        ("simple", 2, "x", false),
        ("modeled_source", 0, "-", false),
        ("opaque_source", 2, "loaded", false),
        ("local_source", 0, "-", false),
        // Python rewrites every entry of the phi that holds the value (`_rewrite_phi`), also
        // the one from a block the header does not dominate.
        ("phi_edge", 2, "x", false),
        ("outside_return", 1, "x", true),
        ("unreachable", 0, "-", false),
        ("pointer", 2, "p", false),
        ("lifetime_only", 0, "-", false),
    ] {
        let f = function(&m, name);
        let h = header(&m, f);
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let mut plan = plan(&mut analysis, h);
        let original: HashSet<_> = plan
            .uses()
            .iter()
            .flat_map(|u| u.group.fixups.iter().map(|f| f.slot))
            .collect();
        assert_eq!(
            plan.collect_invariant_fixups(&mut analysis, &policy)
                .unwrap(),
            expected,
            "{name}"
        );
        let mut slots = HashSet::default();
        let mut additional = vec![];
        for (index, use_) in plan.uses().iter().enumerate() {
            for fixup in use_.group.fixups.iter().flat_map(|f| f.per_slot()) {
                let fixup = &fixup;
                assert!(slots.insert(fixup.slot));
                if original.contains(&fixup.slot) {
                    continue;
                }
                additional.push(fixup.slot);
                assert_eq!(m.name_str(fixup.operand).unwrap(), Some(operand), "{name}");
                assert_eq!(fixup.fully_outside_loop, outside, "{name}");
                assert_eq!(use_.group.all_fixups_outside_loop, outside, "{name}");
                assert_eq!(use_.group.kind, UseKind::Basic);
                assert!(!fixup.post_increment);
                let register = Registers::new(&mut analysis, h)
                    .unwrap()
                    .unknown_value(&use_.group.expression)
                    .unwrap();
                assert_eq!(register, Some(fixup.operand));
                assert!(
                    plan.register_uses()
                        .indices(&use_.group.expression)
                        .unwrap()
                        .contains(&index)
                );
                assert_eq!(use_.formulas().len(), 1);
            }
        }
        assert_eq!(additional.len(), expected);
        let snapshot = format!("{plan:?}");
        assert_eq!(
            plan.collect_invariant_fixups(&mut analysis, &policy)
                .unwrap(),
            0
        );
        assert_eq!(format!("{plan:?}"), snapshot, "{name}");
        plan.generate_next(&mut analysis, &policy).unwrap();
        let snapshot = format!("{plan:?}");
        assert_eq!(
            plan.collect_invariant_fixups(&mut analysis, &policy),
            Err(GenerationError::CollectionAfterGeneration)
        );
        assert_eq!(format!("{plan:?}"), snapshot);
    }
    assert_eq!(format!("{m:?}"), before);
}

#[test]
fn discovery_walks_nested_algebra_and_enclosing_recurrence_inputs() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let policy = X86StrengthReductionPolicy::default();
    for (name, expected) in [("complex", 4), ("nested", 2)] {
        let f = function(&m, name);
        let h = header(&m, f);
        let mut analysis =
            LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
        let mut plan = plan(&mut analysis, h);
        let old: HashSet<_> = plan
            .uses()
            .iter()
            .flat_map(|u| u.group.fixups.iter().map(|f| f.slot))
            .collect();
        assert_eq!(
            plan.collect_invariant_fixups(&mut analysis, &policy)
                .unwrap(),
            expected,
            "{name}"
        );
        let names: HashSet<_> = plan
            .uses()
            .iter()
            .flat_map(|u| u.group.fixups.iter())
            .filter(|f| !old.contains(&f.slot))
            .map(|f| m.name_str(f.operand).unwrap().unwrap())
            .collect();
        assert_eq!(
            names,
            if name == "complex" {
                HashSet::from_iter(["x", "loaded"])
            } else {
                HashSet::from_iter(["x"])
            }
        );
    }
}

fn llvm_check(text: &str, execute: bool) {
    let Some(opt) = std::env::var_os("LLVM_OPT") else {
        return;
    };
    static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
    let path = std::env::temp_dir().join(format!(
        "llparse-invariant-fixups-{}-{}.ll",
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
fn stable(m: &Module) -> String {
    m.verify().unwrap();
    let text = llvm_print::print_module(m).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}
#[test]
fn invariant_fixups_select_and_apply_as_native_formulas() {
    let policy = X86StrengthReductionPolicy::default();
    let layout = llvm_transform::x86_default_data_layout();
    for pipeline in [false, true] {
        let mut m = llvm_parse::parse_module(SOURCE).unwrap();
        let names = [
            "simple",
            "modeled_source",
            "opaque_source",
            "local_source",
            "phi_edge",
            "outside_return",
            "unreachable",
            "complex",
            "nested",
        ];
        for name in names {
            let f = function(&m, name);
            let h = header(&m, f);
            if pipeline {
                llvm_transform::x86_strength_reduce(&mut m, f).unwrap();
            } else {
                let mut analysis = LoopRecurrences::new(&m, f, layout).unwrap();
                let mut plan = plan(&mut analysis, h);
                plan.collect_invariant_fixups(&mut analysis, &policy)
                    .unwrap();
                while plan
                    .generate_next(&mut analysis, &policy)
                    .unwrap()
                    .is_some()
                {}
                let selection =
                    select_formulas(&mut analysis, &plan, &policy, SelectionOptions::default())
                        .unwrap()
                        .unwrap();
                let application =
                    ApplicationPlan::prepare(&mut analysis, h, selection.selected(), &policy)
                        .unwrap();
                let inputs = ExpansionInputs::capture(analysis).unwrap();
                ExpressionExpander::new(&mut m, f, layout, &inputs)
                    .unwrap()
                    .apply(&application)
                    .unwrap();
                llvm_transform::eliminate_dead_code(&mut m, f).unwrap();
            }
        }
        let mut text = stable(&m);
        let originals = SOURCE
            .lines()
            .filter(|l| !l.starts_with("declare "))
            .collect::<Vec<_>>()
            .join("\n");
        text.push_str(
            &originals
                .replace('@', "@original_")
                .replace("@original_llvm.", "@llvm."),
        );
        text.push_str("\ndefine i32 @main() {\nentry:\n");
        let mut count = 0;
        for name in names {
            for enter in [false, true] {
                for seed in 0..32 {
                    let x = match seed % 8 {
                        0 => i64::MIN,
                        1 => i64::MAX,
                        2 => i64::MIN + 1,
                        3 => i64::MAX - 1,
                        _ => seed * 7919 - 131071,
                    };
                    let n = seed % 8;
                    let args = format!("i64 {x}, ptr @cell, i8 {n}, i1 {enter}");
                    text.push_str(&format!(" %old{count} = call i64 @original_{name}({args})\n %new{count} = call i64 @{name}({args})\n %ok{count} = icmp eq i64 %old{count}, %new{count}\n %all{count} = and i1 {}, %ok{count}\n",if count==0 {"true".into()}else{format!("%all{}",count-1)}));
                    count += 1;
                }
            }
        }
        assert_eq!(count, 576);
        text.push_str(&format!(
            " %status = select i1 %all{}, i32 0, i32 1\n ret i32 %status\n}}\n",
            count - 1
        ));
        llvm_check(&text, true);
    }
}

#[test]
fn a_foreign_expression_arena_does_not_partially_update_the_plan() {
    let m = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&m, "simple");
    let h = header(&m, f);
    let mut analysis =
        LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let mut plan = plan(&mut analysis, h);
    let mut other = LoopRecurrences::new(&m, f, llvm_transform::x86_default_data_layout()).unwrap();
    let before = format!("{plan:?}");
    assert!(
        plan.collect_invariant_fixups(&mut other, &X86StrengthReductionPolicy::default())
            .is_err()
    );
    assert_eq!(format!("{plan:?}"), before);
}
