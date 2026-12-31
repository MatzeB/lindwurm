//! Generates the x86 tables (src/x86/gen_tables/mod.rs includes them from OUT_DIR).
//!
//! The tables come from LLVM's TableGen dump of X86.td and from the Python repository, the
//! pinned submodule `python/` (doc/x86_tables.md). Three steps:
//!
//! 1. The dump: `LLPARSE_X86_DUMP` names a directory with `x86.json` and `X86GenInstrInfo.inc`;
//!    otherwise `build/gen`, which `nix build .#tablegen --out-link build/gen` makes and this
//!    script makes itself when it is missing.
//! 2. Python's own generated tables (`make -C python generated-x86`), which the generator reads.
//! 3. `scripts/generate_x86_tables.py` into OUT_DIR.
//!
//! The generator runs when a hash of its inputs differs from the one of the last run (kept in
//! OUT_DIR): the contents of the generator, of the Python repository's sources, of `flake.lock`
//! and of the dump, which is named by its Nix store path (the path is a hash of the contents) and
//! read when it is anywhere else. A timestamp that changes without the contents does nothing.
//!
//! `PYTHON` names the interpreter (default `python3`).

use std::path::{Path, PathBuf};
use std::process::Command;

fn main() {
    let root = PathBuf::from(std::env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let out = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR")).join("x86_tables");
    let python = std::env::var("PYTHON").unwrap_or_else(|_| "python3".to_string());

    // Cargo reruns this script when a timestamp below changes; the hash below decides whether the
    // tables are made again. The Python repository's sources are everything in it but its
    // virtual environment, caches, tests and build products.
    for path in [
        "scripts/generate_x86_tables.py",
        "scripts/tablegen.py",
        "flake.lock",
        "flake.nix",
        "build/gen",
    ] {
        println!("cargo:rerun-if-changed={path}");
    }
    for entry in std::fs::read_dir(root.join("python"))
        .into_iter()
        .flatten()
        .flatten()
    {
        let name = entry.file_name().to_string_lossy().into_owned();
        if !IGNORED.contains(&name.as_str()) {
            println!("cargo:rerun-if-changed=python/{name}");
        }
    }
    println!("cargo:rerun-if-env-changed=LLPARSE_X86_DUMP");
    println!("cargo:rerun-if-env-changed=PYTHON");

    if !root.join("python/x86/instruction_lists.py").exists() {
        fail("the Python repository is not checked out: run `git submodule update --init`");
    }

    // Python str.__repr__ uses its Unicode database for non-ASCII characters.
    // Store just the boundaries at which printability changes, starting at U+0000.
    let printable = out.with_file_name("printable.rs");
    run(Command::new(&python)
        .args(["-c", "print([i for i in range(1, 0x110000) if chr(i).isprintable() != chr(i-1).isprintable()])"])
        .stdout(std::fs::File::create(printable).expect("create printable.rs")));

    #[cfg(feature = "aarch64")]
    aarch64(&root, &python, &out.with_file_name("aarch64_tables"));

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
        .arg("generated-x86"));

    let mut hash = Fnv::new();
    hash.file(&root.join("scripts/generate_x86_tables.py"));
    hash.file(&root.join("scripts/tablegen.py"));
    hash.file(&root.join("flake.lock"));
    hash.tree(&root.join("python"), &root.join("python"));
    let store = dump.canonicalize().unwrap_or_else(|_| dump.clone());
    if store.starts_with("/nix/store") {
        hash.bytes(store.to_string_lossy().as_bytes());
    } else {
        hash.file(&dump.join("x86.json"));
        hash.file(&dump.join("X86GenInstrInfo.inc"));
    }
    let stamp = out.join("inputs.hash");
    let wanted = format!("{:016x}\n", hash.0);
    let tables = ["features", "registers", "instructions", "folds"];
    let current = tables
        .iter()
        .all(|table| out.join(format!("{table}.rs")).exists())
        && std::fs::read_to_string(&stamp).is_ok_and(|text| text == wanted);
    if current {
        return;
    }

    std::fs::create_dir_all(&out).expect("create OUT_DIR/x86_tables");
    run(Command::new(&python)
        .arg(root.join("scripts/generate_x86_tables.py"))
        .args(tables)
        .arg("--dump")
        .arg(&dump)
        .arg("--check-python")
        .arg(root.join("python"))
        .arg("--out")
        .arg(&out)
        .current_dir(&root));

    for table in tables {
        assert!(
            out.join(format!("{table}.rs")).exists(),
            "the generator wrote no {table}.rs"
        );
    }
    std::fs::write(&stamp, wanted).expect("write the inputs hash");
}

/// This target has its own dump and inputs. Never look for either on an x86-only build.
#[cfg(feature = "aarch64")]
fn aarch64(root: &Path, python: &str, out: &Path) {
    const GENERATOR: &str = "scripts/generate_aarch64_tables.py";
    println!("cargo:rerun-if-env-changed=LLPARSE_AARCH64_DUMP");
    println!("cargo:rerun-if-changed={GENERATOR}");
    let dump = match std::env::var_os("LLPARSE_AARCH64_DUMP") {
        Some(path) => PathBuf::from(path),
        None => {
            let dir = root.join("build/aarch64/gen");
            if !dir.join("aarch64.json").exists() {
                std::fs::create_dir_all(dir.parent().unwrap()).expect("create build/aarch64");
                run(Command::new("nix")
                    .args(["build", ".#tablegen-aarch64", "--out-link"])
                    .arg(&dir)
                    .current_dir(root.join("python")));
            }
            dir
        }
    };
    println!("cargo:rerun-if-changed={}", dump.display());
    let dump = dump
        .canonicalize()
        .unwrap_or_else(|e| fail(&format!("{}: {e}", dump.display())));
    let mut hash = Fnv::new();
    for name in ["aarch64.json", "AArch64GenInstrInfo.inc"] {
        let path = dump.join(name);
        if !path.is_file() {
            fail(&format!("missing {}", path.display()));
        }
        println!("cargo:rerun-if-changed={}", path.display());
        if dump.starts_with("/nix/store") {
            hash.bytes(path.to_string_lossy().as_bytes());
        } else {
            hash.file(&path);
        }
    }
    let repo = root.join("python");
    for name in [
        GENERATOR,
        "scripts/tablegen.py",
        "python/Makefile",
        "python/flake.lock",
    ] {
        hash.file(&root.join(name));
    }
    for dir in ["aarch64", "llvmtables", "mir", "ir"] {
        println!("cargo:rerun-if-changed=python/{dir}");
        hash.tree(&repo, &repo.join(dir));
    }
    let stamp = out.join("inputs.hash");
    let wanted = format!("{:016x}\n", hash.0);
    let tables = ["features", "registers", "instructions"];
    if tables
        .iter()
        .all(|table| out.join(format!("{table}.rs")).exists())
        && std::fs::read_to_string(&stamp).is_ok_and(|text| text == wanted)
    {
        return;
    }
    // Store paths all have the same timestamp. Treat both inputs as new
    // when the stamp changes, including a switch between prepared dumps.
    let json = dump.join("aarch64.json");
    let info = dump.join("AArch64GenInstrInfo.inc");
    run(Command::new("make")
        .arg("-C")
        .arg(&repo)
        .arg(format!("PYTHON={python}"))
        .arg(format!("LLPARSE_AARCH64_JSON={}", json.display()))
        .arg(format!("LLPARSE_AARCH64_INSTR_INFO={}", info.display()))
        .arg("-W")
        .arg(json)
        .arg("-W")
        .arg(info)
        .arg("generated-aarch64"));
    run(Command::new(python)
        .arg(root.join(GENERATOR))
        .arg("--dump")
        .arg(dump)
        .arg("--python-repo")
        .arg(repo)
        .arg("--out")
        .arg(out));
    std::fs::write(stamp, wanted).expect("write AArch64 inputs hash");
}

/// What the Python repository holds that is no source of the tables.
const IGNORED: &[&str] = &[
    ".git",
    ".venv",
    ".mypy_cache",
    ".pytest_cache",
    ".ruff_cache",
    "__pycache__",
    "aarch64",
    "build",
    "test",
    "target",
];

/// FNV-1a, 64 bits: enough to notice a change, and fast in a build script.
struct Fnv(u64);

impl Fnv {
    fn new() -> Self {
        Fnv(0xcbf29ce484222325)
    }

    fn bytes(&mut self, bytes: &[u8]) {
        for &byte in bytes {
            self.0 = (self.0 ^ u64::from(byte)).wrapping_mul(0x100000001b3);
        }
    }

    fn file(&mut self, path: &Path) {
        self.bytes(path.to_string_lossy().as_bytes());
        match std::fs::read(path) {
            Ok(contents) => self.bytes(&contents),
            Err(_) => self.bytes(b"<missing>"),
        }
    }

    /// The Python sources below `dir`, in a fixed order.
    fn tree(&mut self, base: &Path, dir: &Path) {
        let mut entries: Vec<_> = std::fs::read_dir(dir)
            .into_iter()
            .flatten()
            .flatten()
            .collect();
        entries.sort_by_key(|entry| entry.file_name());
        for entry in entries {
            let path = entry.path();
            let name = entry.file_name().to_string_lossy().into_owned();
            if IGNORED.contains(&name.as_str()) || (name == "gen" && dir == base.join("aarch64")) {
                continue;
            }
            if path.is_dir() {
                self.tree(base, &path);
            } else if name.ends_with(".py") || name == "Makefile" || name == "flake.lock" {
                self.bytes(
                    path.strip_prefix(base)
                        .unwrap_or(&path)
                        .to_string_lossy()
                        .as_bytes(),
                );
                self.file(&path);
            }
        }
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
