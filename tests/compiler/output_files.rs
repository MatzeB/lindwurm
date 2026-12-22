//! Python's test/x86/emit/cg.output_files.t, for both Rust drivers.
#![cfg(target_os = "linux")]

use std::fs::{self, File};
use std::io::{Read, Seek, Write};
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::Path;
use std::process::{Command, Output};

fn run(dir: &Path, bin: &str, input: &str, output: &str, args: &[&str]) -> Output {
    Command::new(bin)
        .current_dir(dir)
        .args(args)
        .args([input, "-o", output])
        .output()
        .unwrap()
}

fn success(out: Output) {
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}

fn failure(out: Output) {
    assert_eq!(
        out.status.code(),
        Some(1),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    assert!(!out.stderr.is_empty());
    assert!(!String::from_utf8_lossy(&out.stderr).contains("panicked"));
}

#[test]
fn output_files() {
    let root = std::env::temp_dir().join(format!("llparse-output-{}", std::process::id()));
    let _ = fs::remove_dir_all(&root);
    let emit = Path::new(env!("CARGO_MANIFEST_DIR")).join("python/test/x86");
    for bin in [
        env!("CARGO_BIN_EXE_cg_test"),
        env!("CARGO_BIN_EXE_llpc_backend"),
    ] {
        let dir = root.join(Path::new(bin).file_name().unwrap());
        fs::create_dir_all(&dir).unwrap();
        fs::copy(emit.join("emit/external_backend.ll"), dir.join("ok.ll")).unwrap();
        fs::copy(
            emit.join("isel/inline_asm_registers_reject.ll"),
            dir.join("bad.ll"),
        )
        .unwrap();
        let shell = |script: &str| {
            Command::new("bash")
                .current_dir(&dir)
                .args(["-c", script, "test", bin])
                .output()
                .unwrap()
        };
        success(shell(
            r#"umask 027; "$1" -stack-usage-file=out.su ok.ll -o out.s"#,
        ));
        let file = dir.join("out.s");
        let usage = dir.join("out.su");
        let mode = |p: &Path| fs::metadata(p).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode(&file), 0o640);
        assert_eq!(mode(&usage), 0o640);
        let expected = fs::read(&file).unwrap();
        assert!(!expected.is_empty());
        fs::set_permissions(&file, fs::Permissions::from_mode(0o600)).unwrap();
        fs::write(&file, b"old").unwrap();
        fs::write(&usage, b"previous").unwrap();
        failure(run(
            &dir,
            bin,
            "bad.ll",
            "out.s",
            &["-stack-usage-file=out.su"],
        ));
        failure(run(&dir, bin, "bad.ll", "new.s", &[]));
        assert!(!dir.join("new.s").exists());
        assert_eq!(fs::read(&usage).unwrap(), b"previous");
        // cg.inline_asm_qr.t fails during emission. Keep both files even then.
        fs::copy(emit.join("isel/inline_asm_qr_reject.ll"), dir.join("qr.ll")).unwrap();
        let prefix = if bin == env!("CARGO_BIN_EXE_cg_test") {
            "error"
        } else {
            "llpc_backend"
        };
        let message =
            format!("{prefix}: @no_high_byte: invalid operand in inline asm: '# ${{0:h}}'\n");
        for output in ["out.s", "new.s"] {
            let result = run(&dir, bin, "qr.ll", output, &["-stack-usage-file=out.su"]);
            assert_eq!(result.stderr, message.as_bytes());
            assert!(result.stdout.is_empty());
            failure(result);
            assert!(!dir.join("new.s").exists());
            assert_eq!(fs::read(&file).unwrap(), b"old");
            assert_eq!(fs::read(&usage).unwrap(), b"previous");
        }
        // An actual write failure after opening the replacement.
        failure(shell(r#"trap '' XFSZ; ulimit -f 0; "$1" ok.ll -o out.s"#));
        assert_eq!(fs::read(&file).unwrap(), b"old");
        failure(run(&dir, bin, "ok.ll", "absent/out.s", &[]));
        failure(run(&dir, bin, "ok.ll", "/dev/full", &[]));
        failure(run(
            &dir,
            bin,
            "ok.ll",
            "out.s",
            &["-stack-usage-file=/dev/full"],
        ));
        assert_eq!(fs::read(&file).unwrap(), b"old");
        success(run(&dir, bin, "ok.ll", "/dev/null", &[]));
        fs::hard_link(&file, dir.join("old.s")).unwrap();
        symlink("out.s", dir.join("link")).unwrap();
        success(run(&dir, bin, "ok.ll", "link", &[]));
        assert!(dir.join("link").is_symlink());
        assert_eq!(fs::read(&file).unwrap(), expected);
        assert_eq!(fs::read(dir.join("old.s")).unwrap(), b"old");
        assert_eq!(mode(&file), 0o600);
        symlink("/dev/stdout", dir.join("stdout")).unwrap();
        symlink("stdout", dir.join("chained")).unwrap();
        for name in [
            "/dev/stdout",
            "/dev/fd/1",
            "/proc/self/fd/1",
            "/proc/thread-self/fd/1",
            "chained",
            "-",
        ] {
            let path = dir.join("anonymous");
            let mut anonymous = File::create_new(&path).unwrap();
            fs::remove_file(&path).unwrap();
            anonymous.write_all(b"before").unwrap();
            success(
                Command::new(bin)
                    .current_dir(&dir)
                    .args(["ok.ll", "-o", name])
                    .stdout(anonymous.try_clone().unwrap())
                    .output()
                    .unwrap(),
            );
            anonymous.write_all(b"after").unwrap();
            anonymous.rewind().unwrap();
            let mut result = Vec::new();
            anonymous.read_to_end(&mut result).unwrap();
            assert_eq!(
                result,
                [b"before".as_slice(), &expected, b"after"].concat(),
                "{bin} {name}"
            );
        }
        success(shell(
            r#"{ printf before; "$1" ok.ll -o /dev/stdout; printf after; } > group.s"#,
        ));
        assert_eq!(
            fs::read(dir.join("group.s")).unwrap(),
            [b"before".as_slice(), &expected, b"after"].concat()
        );
        success(shell(
            r#"{ printf before >&7; "$1" ok.ll -o /dev/fd/7; printf after >&7; } 7> other.s"#,
        ));
        assert_eq!(
            fs::read(dir.join("other.s")).unwrap(),
            fs::read(dir.join("group.s")).unwrap()
        );
        symlink("missing.s", dir.join("dangling")).unwrap();
        success(run(&dir, bin, "ok.ll", "dangling", &[]));
        assert!(dir.join("dangling").is_symlink());
        assert_eq!(fs::read(dir.join("missing.s")).unwrap(), expected);
        assert!(
            fs::read_dir(&dir).unwrap().all(|p| !p
                .unwrap()
                .file_name()
                .as_encoded_bytes()
                .ends_with(b".tmp"))
        );
    }
    fs::remove_dir_all(root).unwrap();
}
