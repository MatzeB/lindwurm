//! Backend lookup at the code generation drivers' input boundary.
use std::fmt::Write;

fn spell(bytes: &[u8]) -> String {
    // Python decodes with backslashreplace before taking repr(), so the
    // backslash of an invalid byte is itself escaped in the diagnostic.
    let mut text = String::new();
    for chunk in bytes.utf8_chunks() {
        text.push_str(chunk.valid());
        for byte in chunk.invalid() {
            write!(text, "\\x{byte:02x}").unwrap();
        }
    }
    crate::bytes::python_repr(text.as_bytes(), false)
}

fn backend_name(triple: &[u8]) -> Result<&'static str, String> {
    if triple.is_empty() {
        return Ok("x86");
    }
    let architecture = triple
        .split(|&b| b == b'-')
        .next()
        .unwrap()
        .to_ascii_lowercase();
    match architecture.as_slice() {
        b"x86_64" | b"x86_64h" | b"amd64" | b"x86" | b"i386" | b"i486" | b"i586" | b"i686" => {
            Ok("x86")
        }
        b"aarch64" | b"arm64" => Ok("aarch64"),
        _ => Err(format!(
            "unsupported target triple {}: no backend for the architecture {}",
            spell(triple),
            spell(&architecture)
        )),
    }
}

pub(crate) fn target_for_triple(triple: &[u8]) -> Result<(), String> {
    let name = backend_name(triple)?;
    if name != "x86" {
        return Err(format!(
            "unsupported target triple {}: the {name} backend cannot compile yet",
            spell(triple)
        ));
    }
    Ok(())
}

pub(crate) fn resolve_target(triple: &[u8]) -> Result<(), String> {
    target_for_triple(triple)?;
    crate::llvm_ir::keywords::decode_keyword(triple, "target triple").map_err(|e| e.0)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn x86_spellings_and_no_triple_are_x86() {
        for triple in [
            "",
            "x86_64-unknown-linux-gnu",
            "x86_64-apple-macosx14.0.0",
            "x86_64h-apple-darwin",
            "amd64-unknown-freebsd",
            "x86",
            "i386",
            "i486",
            "i586",
            "i686-pc-linux-gnu",
            "X86_64-pc-windows-msvc",
        ] {
            assert_eq!(backend_name(triple.as_bytes()).unwrap(), "x86");
            target_for_triple(triple.as_bytes()).unwrap();
        }
    }

    #[test]
    fn aarch64_spellings() {
        for triple in ["aarch64-unknown-linux-gnu", "arm64-apple-macosx14.0.0"] {
            assert_eq!(backend_name(triple.as_bytes()).unwrap(), "aarch64");
            assert_eq!(
                target_for_triple(triple.as_bytes()).unwrap_err(),
                format!(
                    "unsupported target triple '{triple}': the aarch64 backend cannot compile yet"
                )
            );
        }
    }

    #[test]
    fn architectures_without_backend_are_refused() {
        for triple in [
            "riscv64-unknown-linux-gnu",
            "armv7-unknown-linux-gnueabihf",
            "wasm32",
        ] {
            let arch = triple.split('-').next().unwrap();
            assert_eq!(
                target_for_triple(triple.as_bytes()).unwrap_err(),
                format!(
                    "unsupported target triple '{triple}': no backend for the architecture '{arch}'"
                )
            );
        }
        assert_eq!(
            resolve_target(b"UNKNOWN-\x80-\0").unwrap_err(),
            r"unsupported target triple 'UNKNOWN-\\x80-\x00': no backend for the architecture 'unknown'"
        );
    }

    #[test]
    fn llvm_input_names_the_triple_before_checking_layout() {
        use crate::driver::{Options, compile_llvm};
        let triple = "target triple = \"riscv64-unknown-linux-gnu\"\n";
        let layout = "target datalayout = \"e-\\FF\"\n";
        for text in [
            triple.to_string(),
            format!("{layout}{triple}"),
            format!("{triple}{layout}"),
        ] {
            let error = compile_llvm(text, &Options::default()).unwrap_err();
            assert_eq!(
                error.to_string(),
                "unsupported target triple 'riscv64-unknown-linux-gnu': no backend for the architecture 'riscv64'"
            );
        }
        // Library parsing without the code generator's resolver remains target independent.
        assert_eq!(
            crate::llvm_parse::parse(triple)
                .unwrap()
                .target_triple()
                .unwrap(),
            b"riscv64-unknown-linux-gnu"
        );
    }

    #[test]
    fn mir_selects_its_target_after_the_declarations() {
        use crate::driver::{Options, run_mir};
        let layout = "target datalayout = \"e-m:e-i64:64-n8:16:32:64-S128\"\n";
        let triple = "target triple = \"riscv64-unknown\"\n";
        let error = |s: String| run_mir(s, &Options::default()).unwrap_err().to_string();
        let text = format!("{triple}{layout}");
        assert_eq!(
            crate::mir_parse::parse_file(&text).unwrap().target.triple,
            "riscv64-unknown"
        );
        assert_eq!(
            error(text),
            "line 1: unsupported target triple 'riscv64-unknown': no backend for the architecture 'riscv64'"
        );
        assert_eq!(
            error(format!("{layout}{triple}a = import aarch64\n")),
            "line 2: unsupported target triple 'riscv64-unknown': no backend for the architecture 'riscv64'"
        );
        assert_eq!(
            error(triple.into()),
            "line 2: missing required target datalayout declaration"
        );
        assert_eq!(
            error(format!("target triple = \"\"\n\n{layout}")),
            "line 3: target triple must be non-empty"
        );
        run_mir(
            format!("target triple = \"x86_64-unknown-linux-gnu\"\n{layout}"),
            &Options::default(),
        )
        .unwrap();
    }
}
