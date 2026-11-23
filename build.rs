//! Generates the x86 tables (src/x86/gen_tables/mod.rs includes them from OUT_DIR).
//!
//! The tables come from LLVM's TableGen dump of X86.td and from the Python repository, the
//! pinned submodule `python/` (doc/x86_tables_plan.md). Three steps, each skipped when its result
//! exists:
//!
//! 1. The dump: `LLPARSE_X86_DUMP` names a directory with `x86.json` and `X86GenInstrInfo.inc`;
//!    otherwise `build/gen`, which `nix build .#tablegen --out-link build/gen` makes and this
//!    script makes itself when it is missing.
//! 2. Python's own generated tables (`make -C python`), which the generator reads.
//! 3. `scripts/generate_x86_tables.py` into OUT_DIR.
//!
//! `PYTHON` names the interpreter (default `python3`).

use std::path::{Path, PathBuf};
use std::process::Command;

fn main() {
    let root = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR")).join("x86_tables");
    let python = std::env::var("PYTHON").unwrap_or_else(|_| "python3".to_string());

    // Rerun when an input changes. `python/x86` and `python/mir` hold what the generator imports;
    // moving the submodule's pin rewrites them.
    for path in [
        "scripts/generate_x86_tables.py",
        "flake.lock",
        "flake.nix",
        "python/x86",
        "python/mir",
        "python/regalloc",
        "python/llvm_ir",
        "build/gen",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    println!("cargo:rerun-if-env-changed=LLPARSE_X86_DUMP");
    println!("cargo:rerun-if-env-changed=PYTHON");

    if !root.join("python/x86/instruction_lists.py").exists() {
        fail("the Python repository is not checked out: run `git submodule update --init`");
    }

    let dump = match std::env::var_os("LLPARSE_X86_DUMP") {
        Some(dir) => PathBuf::from(dir),
        None => root.join("build/gen"),
    };
    if !dump.join("x86.json").exists() {
        if std::env::var_os("LLPARSE_X86_DUMP").is_some() {
            fail(&format!(
                "LLPARSE_X86_DUMP={} has no x86.json",
                dump.display()
            ));
        }
        println!("cargo:warning=building LLVM's TableGen dump of X86.td (nix build .#tablegen)");
        run(Command::new("nix")
            .args(["build", ".#tablegen", "--out-link"])
            .arg(root.join("build/gen"))
            .current_dir(&root));
    }

    // Python's generated tables; make knows when they are out of date.
    run(Command::new("make")
        .arg("-C")
        .arg(root.join("python"))
        .arg(format!("PYTHON={python}"))
        .arg(format!(
            "LLPARSE_X86_JSON={}",
            dump.join("x86.json").display()
        ))
        .arg("generated"));

    std::fs::create_dir_all(&out).expect("create OUT_DIR/x86_tables");
    run(Command::new(&python)
        .arg(root.join("scripts/generate_x86_tables.py"))
        .args(["features", "registers", "instructions", "folds"])
        .arg("--dump")
        .arg(&dump)
        .arg("--check-python")
        .arg(root.join("python"))
        .arg("--out")
        .arg(&out)
        .current_dir(&root));

    for table in ["features", "registers", "instructions", "folds"] {
        assert!(
            Path::new(&out).join(format!("{table}.rs")).exists(),
            "the generator wrote no {table}.rs"
        );
    }
}

fn run(command: &mut Command) {
    match command.status() {
        Ok(status) if status.success() => {}
        Ok(status) => fail(&format!("{command:?} failed with {status}")),
        Err(error) => fail(&format!("cannot run {command:?}: {error}")),
    }
}

fn fail(message: &str) -> ! {
    eprintln!("build.rs: {message}");
    std::process::exit(1);
}
