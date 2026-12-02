//! Python's `test/x86/emit/cg.external_backend.t`: the external code generator Clang runs with
//! `-fcodegen-executable`, called by absolute path from another directory with the arguments
//! Clang supplies.

use std::path::{Path, PathBuf};
use std::process::{Command, Output};

fn input() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/x86/emit/external_backend.ll")
}

/// A directory of its own for one test, removed first if an earlier run left it.
fn elsewhere(name: &str) -> PathBuf {
    let directory =
        std::env::temp_dir().join(format!("llpc_backend_{name}_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&directory);
    std::fs::create_dir_all(&directory).unwrap();
    directory
}

fn backend(directory: &Path, arguments: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_llpc_backend"))
        .args(arguments)
        .current_dir(directory)
        .output()
        .unwrap()
}

#[test]
fn clang_arguments_give_assembly() {
    let directory = elsewhere("assembly");
    let input = input();
    let input = input.to_str().unwrap();
    let run = |relocation: &str, dialect: &str, assembly: bool, output: &str| {
        let mut arguments = vec!["-mcmodel=small", relocation, dialect, "-fno-emulated-tls"];
        if assembly {
            arguments.push("-S");
        }
        arguments.extend([input, "-o", output]);
        let result = backend(&directory, &arguments);
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        std::fs::read_to_string(directory.join(output)).unwrap()
    };
    let pic = run(
        "-mrelocation-model=pic",
        "-mtls-dialect=gnu",
        true,
        "with spaces.s",
    );
    for symbol in ["read_counter:", "answer:", "counter:"] {
        assert!(pic.lines().any(|line| line.starts_with(symbol)), "{symbol}");
    }
    assert!(pic.contains("__tls_get_addr"));
    // Clang asks for assembly even if it will turn the assembly into an object.
    let object = run(
        "-mrelocation-model=pic",
        "-mtls-dialect=gnu",
        false,
        "object.s",
    );
    assert_eq!(pic, object);
    let static_ = run(
        "-mrelocation-model=static",
        "-mtls-dialect=gnu",
        false,
        "static.s",
    );
    assert_eq!(pic, static_);
    let gnu2 = run(
        "-mrelocation-model=pic",
        "-mtls-dialect=gnu2",
        false,
        "gnu2.s",
    );
    assert!(gnu2.contains("@tlsdesc") && gnu2.contains("@tlscall"));
    let _ = std::fs::remove_dir_all(&directory);
}

#[test]
fn unsupported_options_fail_before_compiling() {
    let directory = elsewhere("rejected");
    let input = input();
    let input = input.to_str().unwrap();
    // The option, then what the message names: the option and the value it refuses.
    for (option, message) in [
        ("-mcmodel=large", &["-mcmodel:", "large", "small"][..]),
        (
            "-mrelocation-model=dynamic-no-pic",
            &["-mrelocation-model:", "dynamic-no-pic"],
        ),
        ("-mtls-dialect=other", &["-mtls-dialect:", "other"]),
        ("-femulated-tls", &["-femulated-tls is unsupported"]),
        (
            "--stop-before=x86_select_instructions",
            &["unrecognized arguments: --stop-before="],
        ),
    ] {
        let result = backend(&directory, &[option, input, "-o", "rejected.s"]);
        assert_eq!(result.status.code(), Some(1), "{option}");
        let stderr = String::from_utf8_lossy(&result.stderr);
        for part in message {
            assert!(stderr.contains(part), "{option}: {stderr}");
        }
    }
    assert!(!directory.join("rejected.s").exists());
    let _ = std::fs::remove_dir_all(&directory);
}
