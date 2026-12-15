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

/// LLVM's pass adds another `CG Profile` flag each time it runs, so a module optimized twice has
/// two; it is invalid, and the message says which flag repeats, as LLVM's verifier does.
#[test]
fn a_repeated_flag_is_named() {
    let input = r#"target triple = "x86_64-unknown-linux-gnu"
define void @hot_b() { ret void }
define void @hot_a() { call void @hot_b() ret void }
!llvm.module.flags = !{!0, !3}
!0 = !{i32 5, !"CG Profile", !1}
!1 = distinct !{!2}
!2 = !{ptr @hot_a, ptr @hot_b, i64 100}
!3 = !{i32 5, !"CG Profile", !4}
!4 = distinct !{!2}
"#;
    let path = std::env::temp_dir().join(format!("cg_profile_twice_{}.ll", std::process::id()));
    std::fs::write(&path, input).unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg(&path)
        .output()
        .unwrap();
    std::fs::remove_file(&path).unwrap();
    assert!(!output.status.success());
    let message = String::from_utf8_lossy(&output.stderr);
    assert!(
        message.contains(
            "module flag identifiers must be unique (or of 'require' type): !\"CG Profile\""
        ),
        "{message}"
    );
}
