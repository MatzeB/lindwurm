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

/// Split DWARF: `-split-dwarf-file` names the `.dwo` file in the skeleton unit and turns it on;
/// the `.dwo` sections go into the same assembly, for the assembler to move.
/// `-split-dwarf-output` is LLVM's temporary path: it is accepted, never recorded and never
/// written. Without debug information the options change nothing.
#[test]
fn split_dwarf_names_the_dwo_file() {
    let directory = elsewhere("split_dwarf");
    let debug = Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/debuginfo/split_dwarf.ll");
    let debug = debug.to_str().unwrap();
    let temporary = directory.join("llpc-split-tmp");
    let temporary_output = temporary.join("a.dwo");
    let output_option = format!("-split-dwarf-output={}", temporary_output.to_str().unwrap());
    let compile = |arguments: &[&str], output: &str| {
        let result = backend(&directory, arguments);
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        std::fs::read_to_string(directory.join(output)).unwrap()
    };
    let split = compile(
        &[
            "-mcmodel=small",
            "-mrelocation-model=pic",
            "-split-dwarf-file=lib/a.dwo",
            &output_option,
            "-S",
            debug,
            "-o",
            "split.s",
        ],
        "split.s",
    );
    let mut sections: Vec<&str> = split
        .lines()
        .filter_map(|line| line.strip_prefix(".section\t."))
        .filter_map(|rest| rest.split_once(','))
        .map(|(name, _)| name)
        .filter(|name| name.starts_with("debug_") && name.ends_with(".dwo"))
        .collect();
    sections.sort_unstable();
    sections.dedup();
    assert_eq!(
        sections,
        [
            "debug_abbrev.dwo",
            "debug_info.dwo",
            "debug_str.dwo",
            "debug_str_offsets.dwo"
        ]
    );
    assert_eq!(split.matches("\"lib/a.dwo\"").count(), 2);
    assert!(!split.contains("llpc-split-tmp") && !split.contains("split.dwo"));
    assert!(!temporary.exists());
    let unsplit = compile(
        &[
            "-mcmodel=small",
            "-mrelocation-model=pic",
            debug,
            "-o",
            "unsplit.s",
        ],
        "unsplit.s",
    );
    assert!(!unsplit.contains(".dwo"));
    let input = input();
    let input = input.to_str().unwrap();
    let plain = compile(
        &[
            "-mcmodel=small",
            "-mrelocation-model=pic",
            input,
            "-o",
            "plain.s",
        ],
        "plain.s",
    );
    let nodebug = compile(
        &[
            "-mcmodel=small",
            "-mrelocation-model=pic",
            "-split-dwarf-file=a.dwo",
            input,
            "-o",
            "nodebug.s",
        ],
        "nodebug.s",
    );
    assert_eq!(plain, nodebug);
    let _ = std::fs::remove_dir_all(&directory);
}

/// `-trap-unreachable` ends every `unreachable` with `ud2`, with one dash or two as LLVM takes its
/// switches. Without it an empty function has no instruction and no frame description (Python's
/// `cg.clang_argv.t`).
#[test]
fn trap_unreachable_takes_one_dash_or_two() {
    let directory = elsewhere("unreachable");
    std::fs::write(
        directory.join("unreachable.ll"),
        "target triple = \"x86_64-unknown-linux-gnu\"\ndefine void @f() {\n  unreachable\n}\n",
    )
    .unwrap();
    for (option, traps) in [
        (None, 0),
        (Some("-trap-unreachable"), 1),
        (Some("--trap-unreachable"), 1),
    ] {
        let mut arguments: Vec<&str> = option.into_iter().collect();
        arguments.extend(["unreachable.ll", "-o", "unreachable.s"]);
        let result = backend(&directory, &arguments);
        assert!(
            result.status.success(),
            "{}",
            String::from_utf8_lossy(&result.stderr)
        );
        let assembly = std::fs::read_to_string(directory.join("unreachable.s")).unwrap();
        assert_eq!(assembly.matches("ud2").count(), traps, "{option:?}");
        assert_eq!(assembly.matches(".cfi_startproc").count(), traps);
    }
    let _ = std::fs::remove_dir_all(&directory);
}

/// Python's `cg.warn_stack_size.t`: a frame above `"warn-stack-size"` gives LLVM's warning on
/// standard error, one at the limit none, and the assembly is that without the attribute. With debug
/// information it names the file and the line.
#[test]
fn a_frame_above_the_limit_warns() {
    let directory = elsewhere("warn_stack_size");
    let input =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/x86/emit/warn_stack_size.ll");
    let text = std::fs::read_to_string(&input).unwrap();
    let plain: String = ["519", "520", "0"].iter().fold(text, |text, limit| {
        text.replace(&format!(" \"warn-stack-size\"=\"{limit}\""), "")
    });
    assert!(!plain.contains("warn-stack-size"));
    std::fs::write(directory.join("plain.ll"), plain).unwrap();
    let run = |input: &str, output: &str| {
        let arguments = [
            "-mcmodel=small",
            "-mrelocation-model=static",
            input,
            "-o",
            output,
        ];
        let result = backend(&directory, &arguments);
        let stderr = String::from_utf8(result.stderr).unwrap();
        assert!(result.status.success(), "{stderr}");
        let assembly = std::fs::read_to_string(directory.join(output)).unwrap();
        (stderr, assembly)
    };
    let (warning, limited) = run(input.to_str().unwrap(), "limited.s");
    assert_eq!(
        warning,
        "warning: <unknown>:0:0: stack frame size (520) exceeds limit (519) in function 'over'\n"
    );
    let (warning, plain) = run("plain.ll", "plain.s");
    assert_eq!(warning, "");
    assert_eq!(limited, plain);
    let input = input.with_file_name("warn_stack_size_debug.ll");
    let (warning, _) = run(input.to_str().unwrap(), "debug.s");
    assert_eq!(
        warning,
        "warning: big.c:8:0: stack frame size (4008) exceeds limit (100) in function 'big'\n"
    );
    let _ = std::fs::remove_dir_all(&directory);
}

#[test]
fn unsupported_hardening_fails_before_emitting() {
    let directory = elsewhere("hardening");
    let tail = std::fs::read_to_string(input().with_file_name("../calls/tail_target.ll")).unwrap();
    let text = tail.replace(") {\n", ") \"target-features\"=\"+retpoline\" {\n");
    std::fs::write(directory.join("retpoline.ll"), text).unwrap();
    let result = backend(
        &directory,
        &[
            "-mcmodel=small",
            "-mrelocation-model=pic",
            "-S",
            "retpoline.ll",
            "-o",
            "retpoline.s",
        ],
    );
    assert_eq!(result.status.code(), Some(1));
    assert_eq!(
        String::from_utf8(result.stderr).unwrap(),
        "llpc_backend: @kept: unsupported hardening: target feature '+retpoline'\n"
    );
    assert!(!directory.join("retpoline.s").exists());
    std::fs::remove_dir_all(directory).unwrap();
}
