//! Errors Python raises from code whose Rust counterpart has no error path
//! (`llparse::raise`): the drivers report them and exit with status 1, without a panic.
//!
//! A vector of `fp128` lanes reaches `element_bits` in the vector legalization, where Python
//! raises `ValueError("Unsupported X86 vector element type: fp128")`. (`half` lanes no longer do:
//! `isel/half_promotion.rs` converts them, with F16C or lane by lane.)
//!
//! An `inalloca` or `swifterror` allocation of a dynamic size or an over-alignment reaches the
//! dynamic stack lowering (`x86/lower_generic.rs`), where Python raises a `ValueError` too.

use std::path::PathBuf;
use std::process::Command;

use llparse::driver::{self, Options};

const MESSAGE: &str = "Unsupported X86 vector element type: fp128";

/// A copy and a sum of `fp128` vectors in memory.
fn inputs() -> [&'static str; 2] {
    [
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define void @copy(ptr %p, ptr %q) {\n  \
         %x = load <4 x fp128>, ptr %p\n  store <4 x fp128> %x, ptr %q\n  ret void\n}\n",
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define void @sum(ptr %p, ptr %q) {\n  \
         %x = load <2 x fp128>, ptr %p\n  %y = fadd <2 x fp128> %x, %x\n  \
         store <2 x fp128> %y, ptr %q\n  ret void\n}\n",
    ]
}

#[test]
fn fp128_vectors_are_an_error_of_the_driver() {
    for input in inputs() {
        let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
        assert_eq!(error.to_string(), MESSAGE);
    }
}

#[test]
fn fp128_vectors_exit_with_a_diagnostic() {
    let directory = std::env::temp_dir().join(format!("raised_errors_{}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    for (index, input) in inputs().iter().enumerate() {
        let path: PathBuf = directory.join(format!("fp128_{index}.ll"));
        std::fs::write(&path, input).unwrap();
        for (tool, binary) in [
            ("cg_test", env!("CARGO_BIN_EXE_cg_test")),
            ("llpc_backend", env!("CARGO_BIN_EXE_llpc_backend")),
        ] {
            let output = Command::new(binary)
                .arg(&path)
                .arg("-o")
                .arg(directory.join("out.s"))
                .output()
                .unwrap();
            assert_eq!(output.status.code(), Some(1), "{tool} {index}");
            assert_eq!(
                String::from_utf8_lossy(&output.stderr),
                format!("{tool}: {MESSAGE}\n"),
                "{tool} {index}"
            );
        }
    }
    let _ = std::fs::remove_dir_all(&directory);
}

/// An `inalloca` allocation of a dynamic size reaches the dynamic stack lowering, where Python
/// raises `ValueError("inalloca and swifterror allocations are not supported")`.
#[test]
fn inalloca_allocations_are_an_error_of_the_driver() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"\n\
                 declare void @g(ptr)\n\
                 define void @f(i64 %n) {\n  \
                 %a = alloca inalloca i64, i64 %n\n  call void @g(ptr %a)\n  ret void\n}\n";
    let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
    assert_eq!(
        error.to_string(),
        "inalloca and swifterror allocations are not supported"
    );
}

/// Python runs each function's whole pipeline before it looks at the next one's attributes: the
/// first function's error comes first, though the second has an attribute no target takes.
#[test]
fn an_earlier_function_fails_first() {
    let input = format!(
        "{}define void @second() \"no-such-attribute-for-x86\" {{\n  ret void\n}}\n",
        inputs()[0]
    );
    let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
    assert_eq!(error.to_string(), MESSAGE);
}

/// The inline assembly constraint `^Ws` takes a symbol or a block label, no other pointer and no
/// offset from a label (Python's `cg.inline_asm_ws.t`).
#[test]
fn the_symbolic_asm_constraint_refuses_other_values() {
    for operand in [
        "null",
        "getelementptr (i8, ptr blockaddress(@f, %target), i64 1)",
    ] {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             define void @f() {{\n  br label %target\ntarget:\n  \
             call void asm sideeffect \"# ${{0:c}}\", \"^Ws\"(ptr {operand})\n  ret void\n}}\n"
        );
        let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
        assert!(
            error
                .to_string()
                .contains("inline asm constraint ^Ws requires a symbol or block label"),
            "{error}"
        );
    }
}
