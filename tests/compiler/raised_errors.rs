//! Errors Python raises from code whose Rust counterpart has no error path
//! (`llparse::raise`): the drivers report them and exit with status 1, without a panic.
//!
//! A vector of `half` lanes reaches `element_bits` in the vector legalization, where Python
//! raises `ValueError("Unsupported X86 vector element type: half")`: without F16C, which converts
//! such lanes as their bits (`isel/half_promotion.rs`, `x86/half_conversions.rs`).
//!
//! An `inalloca` or `swifterror` allocation of a dynamic size or an over-alignment reaches the
//! dynamic stack lowering (`x86/lower_generic.rs`), where Python raises a `ValueError` too.

use std::path::PathBuf;
use std::process::Command;

use llparse::driver::{self, Options};

const MESSAGE: &str = "Unsupported X86 vector element type: half";

/// An argument and a load of `<8 x half>`, each widened to floats, in a function without F16C.
fn inputs() -> [&'static str; 2] {
    [
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define <8 x float> @widen(<8 x half> %x) #0 {\n  \
         %r = fpext <8 x half> %x to <8 x float>\n  ret <8 x float> %r\n}\n\
         attributes #0 = { \"target-cpu\"=\"x86-64\" \"target-features\"=\"+avx,+avx2\" }\n",
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define void @widen(ptr %p, ptr %q) #0 {\n  \
         %x = load <8 x half>, ptr %p\n  %r = fpext <8 x half> %x to <8 x float>\n  \
         store <8 x float> %r, ptr %q\n  ret void\n}\n\
         attributes #0 = { \"target-cpu\"=\"x86-64\" \"target-features\"=\"+avx,+avx2\" }\n",
    ]
}

#[test]
fn half_vectors_are_an_error_of_the_driver() {
    for input in inputs() {
        let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
        assert_eq!(error.to_string(), MESSAGE);
    }
}

#[test]
fn half_vectors_exit_with_a_diagnostic() {
    let directory = std::env::temp_dir().join(format!("raised_errors_{}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    for (index, input) in inputs().iter().enumerate() {
        let path: PathBuf = directory.join(format!("half_{index}.ll"));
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
