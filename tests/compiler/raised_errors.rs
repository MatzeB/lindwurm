//! Errors Python raises from code whose Rust counterpart has no error path
//! (`llparse::raise`): the drivers report them and exit with status 1, without a panic.
//!
//! A vector of `ppc_fp128` lanes reaches `element_bits` in the vector legalization, where Python
//! raises `ValueError("Unsupported X86 vector element type: ppc_fp128")`, which `legalize_vectors()`
//! makes a refusal with the function's name. (`half` lanes no longer do: `isel/half_promotion.rs`
//! converts them, with F16C or lane by lane.)
//!
//! An `inalloca` or `swifterror` allocation of a dynamic size or an over-alignment reaches the
//! dynamic stack lowering (`x86/lower_generic.rs`), where Python raises a `ValueError` too.

use std::path::PathBuf;
use std::process::Command;

use llparse::driver::{self, Options};

const MESSAGE: &str = "Unsupported X86 vector element type: ppc_fp128";

/// A copy and a sum of `ppc_fp128` vectors in memory.
fn inputs() -> [&'static str; 2] {
    [
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define void @copy(ptr %p, ptr %q) {\n  \
         %x = load <4 x ppc_fp128>, ptr %p\n  store <4 x ppc_fp128> %x, ptr %q\n  ret void\n}\n",
        "target triple = \"x86_64-unknown-linux-gnu\"\n\
         define void @sum(ptr %p, ptr %q) {\n  \
         %x = load <2 x ppc_fp128>, ptr %p\n  %y = fadd <2 x ppc_fp128> %x, %x\n  \
         store <2 x ppc_fp128> %y, ptr %q\n  ret void\n}\n",
    ]
}

#[test]
fn ppc_fp128_vectors_are_an_error_of_the_driver() {
    for (name, input) in ["copy", "sum"].into_iter().zip(inputs()) {
        let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
        assert!(matches!(error, driver::DriverError::RefusedInput(_)));
        assert_eq!(error.to_string(), format!("@{name}: {MESSAGE}"));
    }
}

#[test]
fn ppc_fp128_vectors_exit_with_a_diagnostic() {
    let directory = std::env::temp_dir().join(format!("raised_errors_{}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    for (name, input) in ["copy", "sum"].into_iter().zip(inputs()) {
        let path: PathBuf = directory.join(format!("ppc_fp128_{name}.ll"));
        std::fs::write(&path, input).unwrap();
        for (tool, prefix, binary) in [
            ("cg_test", "error", env!("CARGO_BIN_EXE_cg_test")),
            (
                "llpc_backend",
                "llpc_backend",
                env!("CARGO_BIN_EXE_llpc_backend"),
            ),
        ] {
            let output = Command::new(binary)
                .arg(&path)
                .arg("-o")
                .arg(directory.join("out.s"))
                .output()
                .unwrap();
            assert_eq!(output.status.code(), Some(1), "{tool} {name}");
            assert_eq!(
                String::from_utf8_lossy(&output.stderr),
                format!("{prefix}: @{name}: {MESSAGE}\n"),
                "{tool} {name}"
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
    assert_eq!(error.to_string(), format!("@copy: {MESSAGE}"));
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

/// Inline assembly names no operand register the target lacks, but may clobber any (Python's
/// `test_inline_asm_operand_in_a_register_the_target_lacks` and
/// `test_inline_asm_may_clobber_any_register`).
#[test]
fn inline_asm_operands_need_registers_the_target_has() {
    let compile = |body: &str, features: &str| {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             define void @f(ptr %p) \"target-features\"=\"{features}\" {{\n{body}\n  ret void\n}}\n"
        );
        driver::compile_llvm(input, &Options::default())
    };
    for (name, ty, features) in [
        ("r16", "i64", "+avx512f"),
        ("r31d", "i32", "+avx512f"),
        ("xmm16", "<4 x float>", "+avx2"),
        ("ymm16", "<8 x float>", "+avx2"),
        ("k1", "i16", "+avx2"),
    ] {
        let input = format!(
            "%v = load {ty}, ptr %p\n\
             call void asm sideeffect \"nop\", \"{{{name}}}\"({ty} %v)"
        );
        let output =
            format!("%r = call {ty} asm \"nop\", \"={{{name}}}\"()\nstore {ty} %r, ptr %p");
        for body in [input, output] {
            let error = compile(&body, features).unwrap_err().to_string();
            assert!(
                error.contains(&format!("{name}, which the target does not have")),
                "{error}"
            );
        }
        let clobber = format!("call void asm sideeffect \"nop\", \"~{{{name}}}\"()");
        compile(&clobber, "+sse2").unwrap();
    }
}

/// The compress and expand calls without an instruction (Python's
/// `test_compress_without_an_instruction`): refused by name with what is missing.
#[test]
fn compress_without_an_instruction() {
    const AVX512: &str = "+avx512f,+avx512bw,+avx512dq,+avx512vl";
    let cases = [
        (
            "<8 x i32>",
            "v8i32",
            "+avx512f,+avx512bw",
            "",
            "llvm.x86.avx512.mask.compress.v8i32 needs the avx512dq, avx512vl target features",
        ),
        (
            "<32 x i8>",
            "v32i8",
            AVX512,
            "",
            "llvm.x86.avx512.mask.compress.v32i8 needs the avx512vbmi2 target features",
        ),
        (
            "<8 x double>",
            "v8f64",
            AVX512,
            "\"min-legal-vector-width\"=\"256\" \"prefer-vector-width\"=\"256\"",
            "llvm.x86.avx512.mask.compress.v8f64 needs ZMM registers in a function of a \
             min-legal-vector-width above 256",
        ),
        (
            "<3 x i32>",
            "v3i32",
            AVX512,
            "",
            "X86 has no instruction for llvm.x86.avx512.mask.compress.v3i32",
        ),
    ];
    for (ty, name, features, attributes, message) in cases {
        let lanes = ty[1..].split(' ').next().unwrap();
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             declare {ty} @llvm.x86.avx512.mask.compress.{name}({ty}, {ty}, <{lanes} x i1>)\n\
             define void @f(ptr %p, <{lanes} x i1> %m) \"target-cpu\"=\"haswell\" \
             \"target-features\"=\"{features}\" {attributes} {{\n  \
             %v = load {ty}, ptr %p\n  \
             %r = call {ty} @llvm.x86.avx512.mask.compress.{name}({ty} %v, \
             {ty} zeroinitializer, <{lanes} x i1> %m)\n  \
             store {ty} %r, ptr %p\n  ret void\n}}\n"
        );
        let error = driver::compile_llvm(&input, &Options::default()).unwrap_err();
        assert_eq!(error.to_string(), message);
    }
}

/// Python's cg.inline_asm_registers.t. Even the first (successful) function must
/// leave no assembly behind when the second one runs out of registers.
#[test]
fn inline_asm_registers_reject() {
    let directory = std::env::temp_dir().join(format!("asm_registers_{}", std::process::id()));
    std::fs::create_dir_all(&directory).unwrap();
    let path = directory.join("input.ll");
    let out = directory.join("out.s");
    let input = include_str!("../../python/test/x86/isel/inline_asm_registers_reject.ll");
    for (template, repr) in [
        ("mov $$1, $0", "'mov $$1, $0'"),
        (r"hello\27\0A", r#""hello'\n""#),
        (r"\22\27\0A\FF\C3\A9\E2\80\8B", r#"'"\'\n\udcffé\u200b'"#),
    ] {
        std::fs::write(&path, input.replace("mov $$1, $0", template)).unwrap();
        for (prefix, binary) in [
            ("error", env!("CARGO_BIN_EXE_cg_test")),
            ("llpc_backend", env!("CARGO_BIN_EXE_llpc_backend")),
        ] {
            let result = Command::new(binary)
                .arg(&path)
                .arg("-o")
                .arg(&out)
                .output()
                .unwrap();
            let message = format!(
                "{prefix}: @too_many: inline assembly requires more registers than available: {repr}\n"
            );
            assert_eq!(result.stderr, message.as_bytes());
            assert_eq!(result.status.code(), Some(1));
            assert!(result.stdout.is_empty());
            assert!(!out.exists());
        }
    }
    std::fs::remove_dir_all(directory).unwrap();
}

#[test]
fn unsplit_edge_copy_cannot_overwrite_a_siblings_register() {
    let input = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("python/test/x86/regalloc/noncritical_edge_copies_unsplit.mi");
    let output = std::env::temp_dir().join(format!("unsplit-{}.s", std::process::id()));
    std::fs::write(&output, b"old").unwrap();
    let run = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg("--start-before=x86.regalloc.x86_allocate_registers")
        .arg(input)
        .arg("-o")
        .arg(&output)
        .output()
        .unwrap();
    assert_eq!(run.status.code(), Some(1));
    assert_eq!(
        String::from_utf8(run.stderr).unwrap(),
        "error: @edge_copy: entry: $RSI is reserved at the terminator (read by it or by another successor); the edge needs a block of its own, split before allocation (doc/regalloc.md, \"Edge reconciliation\")\n"
    );
    assert_eq!(std::fs::read(&output).unwrap(), b"old");
    std::fs::remove_file(output).unwrap();
}

#[test]
fn a_critical_edge_must_be_split_before_allocation() {
    // The two edges of the same branch both enter left.
    let original =
        include_str!("../../python/test/x86/regalloc/noncritical_edge_copies_unsplit.mi");
    let (through_left, right) = original.split_once("  ^right(").unwrap();
    let (_, exit) = right.split_once("  ^exit(").unwrap();
    let text = format!(
        "{}  ^exit({exit}",
        through_left.replace("> ^right ", "> ^left ")
    );
    let input = std::env::temp_dir().join(format!("critical-edge-{}.mi", std::process::id()));
    let output = input.with_extension("s");
    std::fs::write(&input, text).unwrap();
    std::fs::write(&output, b"old").unwrap();
    let run = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg("--start-before=x86.regalloc.x86_allocate_registers")
        .arg(&input)
        .arg("-o")
        .arg(&output)
        .output()
        .unwrap();
    assert_eq!(run.status.code(), Some(1));
    assert_eq!(
        run.stderr,
        b"error: @edge_copy: critical edge entry -> left reaches register allocation\n"
    );
    assert_eq!(std::fs::read(&output).unwrap(), b"old");
    std::fs::remove_file(output).unwrap();
    std::fs::remove_file(input).unwrap();
}

#[test]
fn inline_asm_qr_first_reject() {
    let run = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/python/test/x86/isel/inline_asm_qr_first_reject.ll"
        ))
        .output()
        .unwrap();
    assert_eq!(run.status.code(), Some(1));
    assert_eq!(run.stderr, b"error: @first_code_full: inline assembly requires more registers than available: '# $0'\n");
    assert!(run.stdout.is_empty());
}

#[test]
fn inline_asm_reports_the_failed_columns_and_template_number() {
    for (codes, message) in [
        (
            "=&{rax}|m,{eax}|r",
            "inline asm constraint '=&{rax}|m,{eax}|r' has no usable alternative: named early-clobber output overlaps an untied named input; inline asm constraint 'm' for a value of type IntegerType(contained_types=(), bits=64)",
        ),
        (
            "={@ccz}|r,r|r",
            "inline asm template refers to flag output 0",
        ),
    ] {
        let input = format!(
            r##"target triple = "x86_64-unknown-linux-gnu"
define i64 @f(i64 %v) {{
  %out = call i64 asm sideeffect "# $0", "{codes}"(i64 %v)
  ret i64 %out
}}
"##
        );
        let error = driver::compile_llvm(&input, &Options::default()).unwrap_err();
        assert_eq!(error.to_string(), message);
    }
}

#[test]
fn inline_asm_reports_nested_aggregate_types() {
    let input = r#"target triple = "x86_64-unknown-linux-gnu"
%Pair = type <{i32, {}}>
define void @f({[2 x %Pair]} %v) {
  call void asm sideeffect "", "r|x"({[2 x %Pair]} %v)
  ret void
}
"#;
    let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
    assert_eq!(
        error.to_string(),
        concat!(
            "inline asm constraint 'r|x' has no usable alternative: inline asm operand of type ",
            "StructType(contained_types=(ArrayType(contained_types=(IdentifiedStructType(",
            "contained_types=(IntegerType(contained_types=(), bits=32), ",
            "StructType(contained_types=(), packed=False)), packed=True, name='Pair', ",
            "_has_body=True),), num_elements=2),), packed=False)"
        )
    );
}

#[test]
fn unsupported_x86_intrinsic_names_the_function() {
    let run = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg("python/test/x86/isel/unsupported_intrinsic_reject.ll")
        .output()
        .unwrap();
    assert_eq!(run.status.code(), Some(1));
    assert!(run.stdout.is_empty());
    assert_eq!(
        String::from_utf8(run.stderr).unwrap(),
        "error: @scaled_product: unsupported x86 intrinsic llvm.smul.fix.i32\n"
    );
}

#[test]
fn scalable_constant_bitcast_reaches_the_calling_convention_refusal() {
    let input = r#"target triple = "x86_64-unknown-linux-gnu"
define <vscale x 2 x i64> @cast() {
  %v = bitcast <vscale x 4 x i32> zeroinitializer to <vscale x 2 x i64>
  ret <vscale x 2 x i64> %v
}
"#;
    let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
    assert!(matches!(error, driver::DriverError::RefusedInput(_)));
    assert_eq!(
        error.to_string(),
        "x86 does not support scalable vector arguments or results"
    );
}

/// The expansions of `isel/vector_intrinsics.rs` take fixed vectors apart lane by lane. A scalable
/// operand leaves the call to the target, which refuses the type.
#[test]
fn intrinsics_of_scalable_vectors_are_refused() {
    for (result, callee, arguments, types) in [
        (
            "i32",
            "llvm.experimental.cttz.elts.i32.nxv16i1",
            "<vscale x 16 x i1> zeroinitializer, i1 true",
            "<vscale x 16 x i1>, i1",
        ),
        (
            "float",
            "llvm.vector.reduce.fadd.nxv4f32",
            "float 0.0, <vscale x 4 x float> zeroinitializer",
            "float, <vscale x 4 x float>",
        ),
        (
            "float",
            "llvm.vector.reduce.fmax.nxv4f32",
            "<vscale x 4 x float> zeroinitializer",
            "<vscale x 4 x float>",
        ),
        (
            "i32",
            "llvm.vector.reduce.mul.nxv4i32",
            "<vscale x 4 x i32> zeroinitializer",
            "<vscale x 4 x i32>",
        ),
        (
            "i32",
            "llvm.experimental.vector.extract.last.active.nxv4i32",
            "<vscale x 4 x i32> zeroinitializer, <vscale x 4 x i1> zeroinitializer, i32 7",
            "<vscale x 4 x i32>, <vscale x 4 x i1>, i32",
        ),
    ] {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\ndefine {result} @f() {{\n  \
             %r = call {result} @{callee}({arguments})\n  ret {result} %r\n}}\n\
             declare {result} @{callee}({types})\n"
        );
        let error = driver::compile_llvm(&input, &Options::default()).unwrap_err();
        assert!(
            matches!(&error, driver::DriverError::RefusedInput(text)
                if text == "x86 does not support scalable vectors"),
            "{callee}: {error}"
        );
    }
}

/// A bitcast of a vector that the target takes apart to a floating-point type goes through the
/// integer of its width.
#[test]
fn split_vectors_bitcast_to_floating_point_types() {
    for (vector, scalar) in [
        ("<2 x i8>", "half"),
        ("<2 x i8>", "bfloat"),
        ("<16 x i1>", "half"),
        ("<5 x i16>", "x86_fp80"),
    ] {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             define {scalar} @f({vector} %a) {{\n  %r = bitcast {vector} %a to {scalar}\n  \
             ret {scalar} %r\n}}\n"
        );
        driver::compile_llvm(&input, &Options::default())
            .unwrap_or_else(|error| panic!("{vector} to {scalar}: {error}"));
    }
}

/// Vector calls of intrinsics with no lane-wise form (Python's `test_vector_refusals.py`): refused
/// with the names of the function and the intrinsic.
#[test]
fn calls_without_lanes_are_refused_by_name() {
    for (result, callee, arguments) in [
        (
            "<8 x i32>",
            "llvm.vector.interleave2.v8i32",
            "<4 x i32> %v, <4 x i32> %v",
        ),
        (
            "<4 x i1>",
            "llvm.get.active.lane.mask.v4i1.i64",
            "i64 %i, i64 %i",
        ),
        (
            "<16 x i1>",
            "llvm.experimental.vector.match.v16i8.v16i8",
            "<16 x i8> %b, <16 x i8> %b, <16 x i1> %n",
        ),
        (
            "<4 x i32>",
            "llvm.experimental.vector.compress.v4i32",
            "<4 x i32> %v, <4 x i1> %m, <4 x i32> %v",
        ),
        (
            "<4 x i32>",
            "llvm.masked.udiv.v4i32",
            "<4 x i32> %v, <4 x i32> %v, <4 x i1> %m",
        ),
        (
            "<4 x float>",
            "llvm.vector.partial.reduce.fadd.v4f32.v8f32",
            "<4 x float> %f, <8 x float> %g",
        ),
    ] {
        let types: Vec<&str> = arguments
            .split(", ")
            .map(|argument| argument.rsplit_once(' ').unwrap().0)
            .collect();
        let types = types.join(", ");
        let (stored, store) = match result.strip_suffix("i1>") {
            Some(lanes) => (format!("{lanes}i8>"), "sext"),
            None => (result.to_string(), "bitcast"),
        };
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             declare {result} @{callee}({types})\n\
             define void @f(ptr %p, i64 %i) {{\n  \
             %v = load <4 x i32>, ptr %p\n  %m = icmp slt <4 x i32> %v, zeroinitializer\n  \
             %b = load <16 x i8>, ptr %p\n  %n = icmp slt <16 x i8> %b, zeroinitializer\n  \
             %f = load <4 x float>, ptr %p\n  %g = load <8 x float>, ptr %p\n  \
             %r = call {result} @{callee}({arguments})\n  \
             %s = {store} {result} %r to {stored}\n  \
             store {stored} %s, ptr %p\n  ret void\n}}\n"
        );
        let error = driver::compile_llvm(&input, &Options::default()).unwrap_err();
        assert!(
            matches!(&error, driver::DriverError::RefusedInput(text)
                if *text == format!("@f: Cannot scalarize vector call {callee}")),
            "{callee}: {error}"
        );
    }
}

/// The scalar expansion of `scmp` leaves a vector it does not take to the target, which refuses
/// the scalable type.
#[test]
fn a_scalable_three_way_comparison_is_refused() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"\n\
                 declare <vscale x 4 x i32> @llvm.scmp.nxv4i32.nxv4i32(<vscale x 4 x i32>, \
                 <vscale x 4 x i32>)\n\
                 define void @f(ptr %p) {\n  %v = load <vscale x 4 x i32>, ptr %p\n  \
                 %r = call <vscale x 4 x i32> @llvm.scmp.nxv4i32.nxv4i32(<vscale x 4 x i32> %v, \
                 <vscale x 4 x i32> %v)\n  \
                 store <vscale x 4 x i32> %r, ptr %p\n  ret void\n}\n";
    let error = driver::compile_llvm(input, &Options::default()).unwrap_err();
    assert!(matches!(error, driver::DriverError::RefusedInput(_)));
    assert_eq!(error.to_string(), "x86 does not support scalable vectors");
}
