//! The `CG Profile` module flag becomes a `.cg_profile` directive per edge, as llc writes them
//! after the globals: an edge with a null endpoint (a function deleted after the profile was made)
//! is left out, and a count is unsigned.

use std::process::Command;

const INPUT: &str = r#"target triple = "x86_64-unknown-linux-gnu"
define void @hot_b() { ret void }
define void @hot_a() { call void @hot_b() ret void }
define i32 @main() { call void @hot_a() ret i32 0 }
!llvm.module.flags = !{!0}
!0 = !{i32 5, !"CG Profile", !1}
!1 = distinct !{!2, !3, !4}
!2 = !{ptr @hot_a, ptr @hot_b, i64 100000}
!3 = !{ptr @main, ptr @hot_a, i64 -1}
!4 = !{null, ptr @hot_a, i64 7}
"#;

#[test]
fn call_graph_profile_directives() {
    let path = std::env::temp_dir().join(format!("cg_profile_{}.ll", std::process::id()));
    std::fs::write(&path, INPUT).unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg(&path)
        .output()
        .unwrap();
    std::fs::remove_file(&path).unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let assembly = String::from_utf8(output.stdout).unwrap();
    let directives: Vec<&str> = assembly
        .lines()
        .filter(|line| line.contains(".cg_profile"))
        .collect();
    assert_eq!(
        directives,
        [
            "\t.cg_profile hot_a, hot_b, 100000",
            "\t.cg_profile main, hot_a, 18446744073709551615",
        ]
    );
}

/// The errors of compiling `flags` after a target line: a module flag key appears once in
/// `!llvm.module.flags`, as LLVM's verifier requires, except for `Require` entries (Python
/// `test/unit/test_module_flags.py`).
fn errors(name: &str, flags: &str) -> Option<String> {
    let path = std::env::temp_dir().join(format!("module_flags_{name}_{}.ll", std::process::id()));
    std::fs::write(
        &path,
        format!("target triple = \"x86_64-unknown-linux-gnu\"\n{flags}"),
    )
    .unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg(&path)
        .output()
        .unwrap();
    std::fs::remove_file(&path).unwrap();
    (!output.status.success()).then(|| String::from_utf8_lossy(&output.stderr).into_owned())
}

/// LLVM's pass adds another `CG Profile` flag each time it runs, so clang's pipeline run again on
/// its own output leaves two.
#[test]
fn duplicate_key_rejected() {
    let message = errors(
        "duplicate",
        "!llvm.module.flags = !{!0, !1}
!0 = !{i32 5, !\"CG Profile\", !2}
!1 = !{i32 5, !\"CG Profile\", !2}
!2 = distinct !{}
",
    )
    .unwrap();
    assert_eq!(
        message,
        "cg_test: Duplicate module flag \"CG Profile\": module flag identifiers must be unique \
         (or of 'require' type)\n"
    );
}

#[test]
fn duplicate_across_named_metadata() {
    let message = errors(
        "across",
        "!llvm.module.flags = !{!0}
!llvm.module.flags = !{!1}
!0 = !{i32 1, !\"PIC Level\", i32 2}
!1 = !{i32 1, !\"PIC Level\", i32 2}
",
    )
    .unwrap();
    assert!(message.contains("\"PIC Level\""), "{message}");
}

#[test]
fn require_may_repeat() {
    assert_eq!(
        errors(
            "require",
            "!llvm.module.flags = !{!0, !1, !2}
!0 = !{i32 1, !\"foo\", i32 1}
!1 = !{i32 3, !\"foo\", !3}
!2 = !{i32 3, !\"foo\", !3}
!3 = !{!\"foo\", i32 1}
",
        ),
        None
    );
}
