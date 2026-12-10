//! Python's `test/x86/emit/cg.assembly_bytes.t`: assembly keeps the bytes of LLVM strings that
//! are no UTF-8, and a carriage return in them, in a file, on standard output and from the
//! external code generator alike.

use std::path::{Path, PathBuf};
use std::process::{Command, Output};

fn input() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/x86/emit/assembly_bytes.ll")
}

/// A directory of its own for the test, removed first if an earlier run left it.
fn directory() -> PathBuf {
    let directory =
        std::env::temp_dir().join(format!("llparse_assembly_bytes_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&directory);
    std::fs::create_dir_all(&directory).unwrap();
    directory
}

fn succeeded(output: Output) -> Vec<u8> {
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    output.stdout
}

fn contains(haystack: &[u8], needle: &[u8]) -> bool {
    haystack
        .windows(needle.len())
        .any(|window| window == needle)
}

#[test]
fn assembly_keeps_bytes_on_disk_and_on_stdout() {
    let directory = directory();
    let input = input();
    let cg_test = |arguments: &[&str]| {
        succeeded(
            Command::new(env!("CARGO_BIN_EXE_cg_test"))
                .arg(&input)
                .args(arguments)
                .current_dir(&directory)
                .output()
                .unwrap(),
        )
    };
    cg_test(&["-o", "direct.s"]);
    cg_test(&["--asm=body", "-o", "body.s"]);
    let stdout = cg_test(&[]);
    succeeded(
        Command::new(env!("CARGO_BIN_EXE_llpc_backend"))
            .args(["-mcmodel=small", "-S"])
            .arg(&input)
            .args(["-o", "external.s"])
            .current_dir(&directory)
            .output()
            .unwrap(),
    );
    let read = |name: &str| std::fs::read(directory.join(name)).unwrap();
    let direct = read("direct.s");
    assert_eq!(direct, stdout);
    assert_eq!(direct, read("external.s"));
    let line = b"# bytes: \xff\x80\xc3\xa9\rend\n";
    assert!(contains(&direct, line));
    assert!(contains(&read("body.s"), line));
    assert!(contains(&direct, b".data.raw\xff,"));
    assert!(contains(&direct, b"\"symbol\xfe\""));
    std::fs::remove_dir_all(&directory).unwrap();
}
