//! MIR passes run on Python's own output of the stage before them (`NAME.in.mi`) must give
//! Python's output of the pass run on that file (`NAME.out.mi`, made by
//! `cg_test.py --run-pass=PASS NAME.in.mi`; see scripts/llvm2mir_compare.py `--from-stage`).
use llparse::driver::{self, Options, Selection};

fn check(directory: &str, pass: &str, at_least: usize) {
    check_with(directory, pass, &[], at_least);
}

fn check_with(directory: &str, pass: &str, analyses: &[&str], at_least: usize) {
    let passes: Vec<String> = pass
        .split(',')
        .filter(|p| !p.is_empty())
        .map(str::to_string)
        .collect();
    let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/fixtures/mir_passes")
        .join(directory);
    let options = Options {
        selection: Selection {
            run_pass: Some(passes.clone()),
            analyses: analyses.iter().map(|a| a.to_string()).collect(),
            ..Selection::default()
        },
        ..Options::default()
    };
    let mut checked = 0;
    for entry in std::fs::read_dir(&dir).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_name().unwrap().to_string_lossy().to_string();
        let Some(stem) = name.strip_suffix(".in.mi") else {
            continue;
        };
        let text = std::fs::read_to_string(&path).unwrap();
        let expected = std::fs::read_to_string(dir.join(format!("{stem}.out.mi"))).unwrap();
        let actual = driver::compile(&format!("{stem}.mi"), &text, &options)
            .unwrap()
            .into_utf8()
            .unwrap();
        assert_eq!(actual, expected, "{}", path.display());
        checked += 1;
    }
    assert!(checked >= at_least);
}

#[test]
fn unread_loads_are_removed_as_python_does() {
    check("unread_loads", "isel.unread_loads.remove_unread_loads", 3);
}

#[test]
fn constants_are_shared_as_python_does() {
    check("cse_constants", "isel.cse.cse_constants", 3);
}

#[test]
fn selects_become_diamonds_as_python_does() {
    check(
        "lower_selects",
        "x86.isel.lower_selects.lower_x86_selects",
        2,
    );
}

#[test]
fn conditions_are_split_as_python_does() {
    check(
        "split_conditions",
        "x86.isel.branch_conditions.split_x86_conditions",
        3,
    );
}

#[test]
fn wide_integers_become_limbs_as_python_does() {
    check("wide_integers", "isel.wide_integers.lower_wide_integers", 3);
}

#[test]
fn switches_are_lowered_as_python_does() {
    check("switches", "x86.isel.lower_switch.lower_x86_switches", 3);
}

#[test]
fn abi_and_scalar_types_are_legalized_as_python_does() {
    check(
        "abi_and_scalars",
        "x86.isel.abi_phases.plan_x86_abi,isel.legalize.legalize_scalar_types,x86.isel.abi_phases.materialize_x86_abi,isel.legalize.legalize_scalar_operations",
        4,
    );
}

#[test]
fn analysis_notes_are_printed_as_python_does() {
    // `cg_test.py --run-pass= --print-analysis=regalloc.liveness,regalloc.pressure NAME.in.mi`
    check_with(
        "analyses",
        "",
        &["regalloc.liveness", "regalloc.pressure"],
        3,
    );
}

#[test]
fn loop_and_flow_notes_are_printed_as_python_does() {
    check_with("analyses_flow", "", &["regalloc.loops", "regalloc.flow"], 3);
}

#[test]
fn state_notes_are_printed_as_python_does() {
    check_with("analyses_state", "", &["regalloc.state"], 3);
}

#[test]
fn unwind_and_exception_notes_are_printed_as_python_does() {
    check_with(
        "analyses_unwind",
        "",
        &["x86.unwind.cfi_rows", "x86.lsda.exception_table"],
        2,
    );
}

#[test]
fn loop_call_room_keeps_the_outer_record_in_a_register() {
    // Python 827fcc289, ahead of the pinned expectations in this file.
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .args([
            "--run-pass=x86.regalloc.x86_allocate_registers",
            "--check-regalloc",
            "python/test/x86/regalloc/regalloc_nested_lookup.mi",
        ])
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let text = String::from_utf8(output.stdout).unwrap();
    let (_, inner) = text.split_once("\n  ^inner.preheader(").unwrap();
    let (edges, _) = inner.split_once("\n  ^bad2(").unwrap();
    assert!(!edges.contains("[stack"), "{edges}");
}
