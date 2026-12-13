//! Which counts a profile summary calls hot and cold, and the blocks of a function that follow
//! from them (Python's `test/unit/test_cold_blocks.py`).
use std::collections::BTreeSet;

use llparse::driver::{self, Options, Selection};
use llparse::llvm_analysis::profile_summary::{ProfileThresholds, profile_thresholds};
use llparse::mir::cold_blocks::cold_blocks;
use llparse::mir::{FunctionProperty, Module, ProfileCounts};

fn summary(hot: u64, cold: u64, kind: &str, total: Option<u64>) -> String {
    let total_count = if total.is_some() { ", !8" } else { "" };
    let total = total.unwrap_or(0);
    format!(
        "
!llvm.module.flags = !{{!1}}
!1 = !{{i32 1, !\"ProfileSummary\", !2}}
!2 = !{{!3{total_count}, !4}}
!3 = !{{!\"ProfileFormat\", !\"{kind}\"}}
!4 = !{{!\"DetailedSummary\", !5}}
!5 = !{{!6, !7}}
!6 = !{{i32 990000, i64 {hot}, i32 4}}
!7 = !{{i32 999999, i64 {cold}, i32 9}}
!8 = !{{!\"TotalCount\", i64 {total}}}
"
    )
}

fn thresholds(text: &str) -> Option<ProfileThresholds> {
    let module = llparse::llvm_parse::parse_module(text).unwrap();
    profile_thresholds(&module)
}

#[test]
fn no_count_is_both_hot_and_cold() {
    for (hot, cold, total, expected) in [
        (1000, 2, None, (1000, 2, 2)),
        (7, 7, None, (7, 6, 6)),
        (0, 0, None, (1, 0, 0)),
        // Cold code ran at most a millionth of all executions.
        (1000, 2, Some(2_000_000), (1000, 2, 2)),
        (1000, 2, Some(1_999_999), (1000, 2, 1)),
        (1000, 2, Some(999_999), (1000, 2, 0)),
        (
            333_333_333,
            333_333_333,
            Some(4_333_333_340),
            (333_333_333, 333_333_332, 4333),
        ),
    ] {
        assert_eq!(
            thresholds(&summary(hot, cold, "InstrProf", total)),
            Some(ProfileThresholds {
                hot: Some(expected.0),
                cold: Some(expected.1),
                cold_code: Some(expected.2),
                sample: false
            })
        );
    }
}

#[test]
fn no_summary_gives_no_thresholds() {
    assert_eq!(thresholds("define void @f() { ret void }"), None);
}

/// The module after the transfer from LLVM, printed and read back.
fn transferred(text: &str) -> Module {
    let options = Options {
        selection: Selection {
            stop_after: Some("isel.llvm2mir.llvm2mir".into()),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mir = driver::compile_llvm(text, &options).unwrap();
    llparse::mir_parse::parse_file(mir.as_bytes()).unwrap()
}

/// `@f` entered `count` times, whose block ^rare runs in 1% of the calls and makes a call that a
/// sampled profile saw `calls` times.
fn profiled(count: u64, kind: &str, calls: u64) -> Module {
    let (attachment, weights) = match calls {
        0 => ("", String::new()),
        _ => (
            ", !prof !12",
            format!("!12 = !{{!\"branch_weights\", i32 {calls}}}\n"),
        ),
    };
    transferred(&format!(
        "declare void @g()
define void @f(i1 %c) !prof !10 {{
entry:
  br i1 %c, label %rare, label %usual, !prof !11
rare:
  call void @g(){attachment}
  br label %usual
usual:
  ret void
}}
!10 = !{{!\"function_entry_count\", i64 {count}}}
!11 = !{{!\"branch_weights\", i32 1, i32 99}}
{weights}{}",
        summary(1000, 2, kind, None)
    ))
}

/// The names of the cold blocks but the exit, and whether the whole function is cold.
fn cold(module: &Module) -> (BTreeSet<String>, bool) {
    let (context, function) = (&module.contexts[0], &module.functions[0]);
    let exit = function.exit(context);
    let names = cold_blocks(context, function)
        .into_iter()
        .filter(|&block| Some(block) != exit)
        .map(|block| context.block(block).label.to_text())
        .collect();
    (names, function.properties.contains(&FunctionProperty::Cold))
}

#[test]
fn blocks_are_cold_up_to_the_rounded_count() {
    let names = |names: &[&str]| names.iter().map(|name| name.to_string()).collect();
    let all = ["entry", "rare", "usual"];
    for (count, expected) in [
        // 1% of 249 is 2.49, which rounds to the cold count; of 251 to 3.
        (249, &["rare"][..]),
        (251, &[]),
        (0, &all),
        (2, &all),
    ] {
        let module = profiled(count, "InstrProf", 0);
        assert_eq!(
            module.functions[0].profile_counts,
            Some(ProfileCounts {
                entry: count,
                cold: 2
            })
        );
        assert_eq!(
            cold(&module),
            (names(expected), expected.len() == 3),
            "{count}"
        );
    }
}

#[test]
fn sampled_calls_contradict_a_cold_entry() {
    assert!(cold(&profiled(0, "SampleProfile", 0)).1);
    let module = profiled(0, "SampleProfile", 500);
    assert_eq!(module.functions[0].profile_counts, None);
    assert_eq!(cold(&module), (BTreeSet::new(), false));
}

#[test]
fn no_summary_gives_no_cold_blocks() {
    let module = transferred(
        "define void @f() !prof !0 { ret void }\n!0 = !{!\"function_entry_count\", i64 0}\n",
    );
    assert_eq!(module.functions[0].profile_counts, None);
    assert_eq!(cold(&module), (BTreeSet::new(), false));
}

#[test]
fn a_profile_line_needs_both_counts() {
    let text = "target triple = \"x86_64-unknown-linux-gnu\"\n\
                target datalayout = \"e-m:e-i64:64-n8:16:32:64-S128\"\n\
                func @f {\n  profile entry=3\n}\n";
    let error = llparse::mir_parse::parse_file(text).unwrap_err();
    assert_eq!(error.message, "expected 'cold=' and a count");
}
