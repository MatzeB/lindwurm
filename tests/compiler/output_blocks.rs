use llparse::driver::{self, BlockMode};
use llparse::mir::output_blocks::{
    check_text, read_test_file, scan_spans, split_output, update_text,
};

const INPUT: &str = "// RUN: --run-pass=\ntarget triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-m:e-i64:64-f80:128-n8:16:32:64-S128\"\ndata {\ndeclare i32 @f(i32)\n}\ng = import generic\nfunc @f {\n  ^entry(%0:state, %x:llvm<i32>):\n    g.return\n    > ^exit %0, %x\n  ^exit(%1:state, %2:llvm<i32>):\n}\n";

fn printed() -> String {
    driver::compile("t.mi", INPUT, &driver::Options::default())
        .unwrap()
        .into_utf8()
        .unwrap()
}

#[test]
fn spans_skip_data_blocks_and_comments() {
    let text = "// func @no {\ntarget triple = \"t\"\ndata {\nfunc @fake {\n}\ng = import generic\nfunc @a {\n}\n// }\nfunc @\"b c\" { // }\n  ^e(%0:state):\n}\n";
    let spans = scan_spans(text).unwrap();
    let names: Vec<_> = spans
        .functions
        .iter()
        .map(|f| (f.name.as_str(), f.first, f.last))
        .collect();
    assert_eq!(names, [("a", 6, 7), ("b c", 9, 11)]);
    assert_eq!(spans.header_last, Some(5));
    assert!(scan_spans("func @a {\n} x\n").is_err());
    assert!(scan_spans("func @a {\n}\nfunc @a {\n}\n").is_err());
}

#[test]
fn update_inserts_replaces_and_removes_blocks_and_check_reports_them() {
    let actual = printed();
    let output = split_output(&actual).unwrap();
    let test = read_test_file(INPUT).unwrap();
    let updated = update_text(&test, &output, false, false).unwrap();
    assert!(updated.contains("// ```output\n// func @f {"));
    // A second update changes nothing, and the check passes.
    let again = read_test_file(&updated).unwrap();
    assert_eq!(update_text(&again, &output, false, false).unwrap(), updated);
    assert!(
        check_text(&again, &output, "t.mi", "t.mi.err", false, false, false)
            .unwrap()
            .is_empty()
    );
    // A changed block is a diff; a block out of place goes.
    let stale = updated.replace("g.return\n", "g.return2\n").replacen(
        "// ```output",
        "// ```output\n// x\n// ```\n\n// ```output",
        1,
    );
    let stale_test = read_test_file(&stale).unwrap();
    assert_eq!(stale_test.orphans.len(), 1);
    let problems = check_text(
        &stale_test,
        &output,
        "t.mi",
        "t.mi.err",
        false,
        false,
        false,
    )
    .unwrap()
    .concat();
    assert!(problems.contains("output block out of place"), "{problems}");
    // Preamble tracking is on request.
    let with = update_text(&test, &output, true, true).unwrap();
    assert!(with.contains("// ```preamble") && with.contains("// ```postamble"));
}

#[test]
fn check_leaves_an_err_file_and_update_rewrites_the_test() {
    let dir = std::env::temp_dir().join(format!("llparse-blocks-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("t.mi");
    std::fs::write(&path, INPUT).unwrap();
    let actual = printed();
    let report = driver::check_output_blocks(
        &path,
        INPUT.as_bytes(),
        actual.as_bytes(),
        &Vec::new(),
        BlockMode::default(),
    );
    assert!(
        !report.ok && report.stdout.contains("has no output block"),
        "{}",
        report.stdout
    );
    assert!(dir.join("t.mi.err").exists());
    let report = driver::check_output_blocks(
        &path,
        INPUT.as_bytes(),
        actual.as_bytes(),
        &Vec::new(),
        BlockMode {
            update: true,
            ..Default::default()
        },
    );
    assert!(report.ok && report.stdout.contains("updated"));
    let text = std::fs::read_to_string(&path).unwrap();
    let report = driver::check_output_blocks(
        &path,
        text.as_bytes(),
        actual.as_bytes(),
        &Vec::new(),
        BlockMode::default(),
    );
    assert!(report.ok);
    assert!(!dir.join("t.mi.err").exists());
    std::fs::remove_dir_all(&dir).unwrap();
}
