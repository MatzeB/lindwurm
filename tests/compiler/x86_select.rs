//! x86 instruction selection, compared with Python's output (`cg_test.py
//! --stop-after=x86.isel.x86_select_instructions`).
use llparse::driver::{self, Options, Selection};

fn select(path: &str) -> String {
    let text = std::fs::read_to_string(format!(
        "{}/tests/fixtures/{path}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap();
    let selection = Selection {
        stop_after: Some("x86.isel.x86_select_instructions".to_string()),
        ..Selection::default()
    };
    driver::compile(
        path,
        &text,
        &Options {
            selection,
            ..Options::default()
        },
    )
    .unwrap()
    .into_utf8()
    .unwrap()
}

fn golden(input: &str, expected: &str) {
    let want = std::fs::read_to_string(format!(
        "{}/tests/fixtures/{expected}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap();
    assert_eq!(select(input), want);
}

#[test]
fn constants_arguments_undef_and_void_returns() {
    golden(
        "x86_select_scalar_returns.ll",
        "x86_select_scalar_returns.mi",
    );
}

#[test]
fn loads_stores_globals_allocas_and_pointer_sums() {
    golden("x86_select_memory.ll", "x86_select_memory.mi");
}

#[test]
fn ptrtoaddr_is_selected_like_ptrtoint() {
    golden("x86_select_ptrtoaddr.ll", "x86_select_ptrtoaddr.mi");
}

#[test]
fn a_returned_parameter_does_not_change_the_calling_convention() {
    golden("x86_select_returned.ll", "x86_select_returned.mi");
}

#[test]
fn constant_gep_with_inrange_is_selected_like_one_without() {
    golden("x86_select_inrange_gep.ll", "x86_select_inrange_gep.mi");
}

#[test]
fn vector_float_lanes_may_be_bit_words_or_values() {
    golden(
        "x86_select_vector_float_lanes.ll",
        "x86_select_vector_float_lanes.mi",
    );
}

#[test]
fn llvm_load_relative_is_expanded_to_a_stateful_load_and_pointer_adds() {
    golden("x86_select_load_relative.ll", "x86_select_load_relative.mi");
}

#[test]
fn floating_lanes_of_split_vector_constants_are_floating_constants() {
    golden(
        "x86_select_float_splat_lanes.ll",
        "x86_select_float_splat_lanes.mi",
    );
}

#[test]
fn constant_ptrtoaddr_expands_like_ptrtoint() {
    golden(
        "x86_select_ptrtoaddr_constant.ll",
        "x86_select_ptrtoaddr_constant.mi",
    );
}

#[test]
fn vector_members_of_a_returned_struct_are_extracted_like_scalar_ones() {
    golden(
        "x86_select_vector_struct_return.ll",
        "x86_select_vector_struct_return.mi",
    );
}

#[test]
fn byval_arguments_of_an_indirect_call_come_from_the_call_site() {
    golden(
        "x86_select_byval_indirect.ll",
        "x86_select_byval_indirect.mi",
    );
}

#[test]
fn pointer_vector_lanes_that_are_constant_expressions_are_taken_apart_whole() {
    golden(
        "x86_select_pointer_vector_lanes.ll",
        "x86_select_pointer_vector_lanes.mi",
    );
}

/// The constant pool has the bits of every `x86_fp80` constant, NaNs and denormals included.
#[test]
fn fp80_constants_keep_their_bits() {
    for bits in [
        "7FFFC000000000000000",
        "FFFFC000000000000000",
        "7FFFC000000000000001",
        "7FFF8000000000000001",
        "FFFF8000000000000000",
        "00000000000000000003",
        "4000C90FDAA22168C235",
        "7FFEFFFFFFFFFFFFFFFF",
    ] {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             define x86_fp80 @f() {{\n  ret x86_fp80 0xK{bits}\n}}\n"
        );
        let assembly = llparse::driver::compile_llvm(input, &Default::default())
            .unwrap()
            .into_utf8()
            .unwrap();
        let name = format!("fldt\t.Lconst.f.v128.000000000000{}", bits.to_lowercase());
        assert!(assembly.contains(&name), "{assembly}");
    }
}

/// A call that passes on the function's own `sret` pointer may be a tail call, whether the attribute
/// is on the call, as for every indirect one, or on the declaration it names.
#[test]
fn tail_calls_pass_on_the_sret_pointer() {
    let sret = "ptr sret(%byval.sret) align 8";
    for (own, declared, written, callee, tail) in [
        (sret, "ptr", sret, "%p", true),
        (sret, "ptr", "ptr", "%p", false),
        ("ptr", "ptr", sret, "%p", false),
        ("ptr", "ptr", "ptr", "%p", true),
        (sret, "ptr", sret, "@g", true),
        (sret, sret, "ptr", "@g", true),
        (sret, "ptr", "ptr", "@g", false),
        ("ptr", sret, "ptr", "@g", false),
    ] {
        let input = format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\n\
             %byval.sret = type {{ i64, i64, i64, i64 }}\n\
             declare void @g({declared})\n\
             define void @f({own} %r, ptr %p) {{\n  \
             tail call void {callee}({written} %r)\n  ret void\n}}\n"
        );
        let output = llparse::driver::compile_llvm(input.clone(), &Default::default())
            .expect(&input)
            .to_text();
        assert_eq!(!output.contains("call"), tail, "{input}{output}");
    }
}

/// Parameters that LLVM passes in a register of their own or in an outgoing stack block, and `inreg`
/// where the convention does not ignore it, are refused on a definition, on a call and on a
/// declaration whose call does not repeat the attribute (Python's `cg.parameter_attributes.t`).
#[test]
fn unsupported_parameter_attributes_are_refused() {
    let source = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/python/test/x86/calls/parameter_attributes_reject.ll"
    ))
    .unwrap();
    let mut refused = Vec::new();
    for attribute in [
        "swiftself",
        "swiftasync",
        "swifterror",
        "inalloca",
        "preallocated",
    ] {
        for (function, named) in [("define", "define"), ("decl", "callee"), ("call", "call")] {
            // The parser takes only a `swifterror` value for such a parameter.
            if (attribute, function) != ("swifterror", "decl") {
                refused.push((
                    format!("{function}_{attribute}"),
                    format!("@{named}_{attribute}: unsupported parameter attribute {attribute}"),
                ));
            }
        }
    }
    for (function, named, kind) in [
        ("define_inreg", "define_inreg", "parameter"),
        ("decl_inreg", "callee_inreg", "parameter"),
        ("call_result_inreg", "call_result_inreg", "return"),
        ("aggregate_inreg", "aggregate_inreg", "return"),
    ] {
        refused.push((
            function.to_string(),
            format!("@{named}: unsupported {kind} attribute inreg"),
        ));
    }
    for (function, message) in refused {
        let options = llparse::driver::Options {
            functions: vec![function.as_bytes().into()],
            ..Default::default()
        };
        let error = llparse::driver::compile_llvm(source.clone(), &options).expect_err(&function);
        assert!(matches!(
            error,
            llparse::driver::DriverError::RefusedInput(_)
        ));
        assert_eq!(error.to_string(), message, "{function}");
    }
}

/// `inreg` changes nothing in the C convention and fastcc.
#[test]
fn inreg_is_ignored_by_the_sysv_conventions() {
    let source = std::fs::read_to_string(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/python/test/x86/calls/inreg_abi.ll"
    ))
    .unwrap();
    assert!(source.contains("inreg "));
    let compile = |text: String| {
        llparse::driver::compile_llvm(text, &Default::default())
            .unwrap()
            .to_text()
    };
    assert_eq!(compile(source.replace("inreg ", "")), compile(source));
}

/// An invoke copies the memory of an argument that is `byval` only on the declaration, as a call
/// does.
#[test]
fn an_invoke_passes_declared_byval_arguments_in_memory() {
    let input = "target triple = \"x86_64-unknown-linux-gnu\"
%T = type { i64, i64 }
declare i32 @personality(...)
declare void @g(i32, ptr byval(%T))
define void @f(ptr %p) personality ptr @personality {
  invoke void @g(i32 1, ptr %p) to label %done unwind label %unwind
done:
  ret void
unwind:
  %lp = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %lp
}
";
    let assembly = llparse::driver::compile_llvm(input, &Default::default())
        .unwrap()
        .to_text();
    assert!(assembly.contains("movups\t%xmm0, (%rsp)"), "{assembly}");
}

/// The register operand is named by the selected XMM, YMM or ZMM form.
#[test]
fn packed_abs_uses_the_source_of_the_selected_form() {
    for (width, register) in [(128, "xmm0"), (256, "ymm0"), (512, "zmm0")] {
        for (bits, suffix) in [(8, "b"), (16, "w"), (32, "d"), (64, "q")] {
            let lanes = width / bits;
            let ty = format!("<{lanes} x i{bits}>");
            let name = format!("llvm.abs.v{lanes}i{bits}");
            let input = format!(
                r#"target triple = "x86_64-unknown-linux-gnu"
declare {ty} @{name}({ty}, i1)
define {ty} @f({ty} %a) "target-cpu"="skylake-avx512" "min-legal-vector-width"="{width}" {{
  %r = call {ty} @{name}({ty} %a, i1 false)
  ret {ty} %r
}}
"#
            );
            let assembly = driver::compile_llvm(input, &Options::default())
                .unwrap()
                .to_text();
            let expected = format!("vpabs{suffix}\t%{register}, %{register}");
            assert!(assembly.contains(&expected), "{name}: {assembly}");
        }
    }
}

/// Python's cg.inline_asm_qr.t.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn inline_asm_qr() {
    let input = include_str!("../../python/test/x86/isel/inline_asm_qr.ll");
    let output = driver::compile_llvm(input, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    let templates: Vec<_> = output
        .split("#APP\n")
        .skip(1)
        .map(|asm| asm.lines().next().unwrap().trim())
        .collect();
    assert_eq!(
        templates,
        [
            "movb %dh, %dl",
            "movb %cl, %dh",
            "leaq 1(%rbp), %rbp",
            "addw %cx, %dx",
            "movzbl %dl, %edx",
            "movzwl %dx, %edx",
            "movl %edx, %edx",
            "movzbl %dl, %edx",
            "movzbl %sil, %esi",
            "movzwl %si, %esi",
            "movl %esi, %esi",
            "movzbl %sil, %esi",
            "movb %dh, %dl",
        ]
    );
    super::run_with_checker("x86/isel/inline_asm_qr", &["--check-regalloc"]);
}

#[test]
fn inline_asm_first_register_code() {
    let input = include_str!("../../python/test/x86/isel/inline_asm_qr_first_reject.ll");
    // All four high-byte registers are clobbered. Only Q's class is exhausted.
    for codes in ["Qr", "QR", "gQ", "Qg"] {
        let err = driver::compile_llvm(
            input.replace("=Qr", &format!("={codes}")),
            &Options::default(),
        )
        .unwrap_err();
        assert_eq!(
            err.to_string(),
            "@first_code_full: inline assembly requires more registers than available: '# $0'",
            "{codes}"
        );
    }
    for codes in ["rQ", "RQ", "g"] {
        driver::compile_llvm(
            input.replace("=Qr", &format!("={codes}")),
            &Options::default(),
        )
        .unwrap();
    }
}

/// Python's cg.inline_asm_clobbers.t.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn inline_asm_clobbers() {
    super::run_with_checker("x86/isel/inline_asm_clobbers", &["--check-regalloc"]);
}

/// Python's cg.unreachable_blocks.t.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn unreachable_blocks() {
    super::run_with_checker(
        "x86/conditions/unreachable_blocks",
        &["--verify-each", "--check-regalloc"],
    );
}

#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn duplicate_targets() {
    super::run_with_checker("x86/conditions/duplicate_targets", &["--check-regalloc"]);
}

#[test]
fn asm_only_stack_reference_keeps_lifetime_markers() {
    let mut options = Options::default();
    options.selection.stop_after = Some("x86.isel.x86_select_instructions".into());
    let selected = driver::compile(
        "asm_local.ll",
        r#"target triple = "x86_64-unknown-linux-gnu"
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
define void @asm_local() {
  %slot = alloca i32, align 4
  call void @llvm.lifetime.start.p0(ptr %slot)
  call void asm sideeffect "movl $$1, $0", "=*m"(ptr elementtype(i32) %slot)
  call void @llvm.lifetime.end.p0(ptr %slot)
  ret void
}
"#,
        &options,
    )
    .unwrap()
    .into_utf8()
    .unwrap();
    let markers: Vec<_> = selected
        .lines()
        .filter(|line| line.contains("x.LIFETIME_") || line.contains("x.INLINEASM"))
        .collect();
    assert_eq!(markers.len(), 3, "{selected}");
    assert!(markers[0].contains("x.LIFETIME_START"));
    assert!(markers[1].contains("x.INLINEASM"));
    assert!(markers[2].contains("x.LIFETIME_END"));
}

#[test]
fn musttail_cannot_drop_the_callers_boolean_extension() {
    let source = r#"target triple = "x86_64-unknown-linux-gnu"
declare i1 @g(i32)
define zeroext i1 @f(i32 %x) {
  %r = musttail call i1 @g(i32 %x)
  ret i1 %r
}
"#;
    let error = llparse::driver::compile_llvm(source, &Default::default()).unwrap_err();
    assert!(
        error.to_string().ends_with(
            "Unsupported musttail call: the callee does not extend the result as the function does"
        ),
        "{error}"
    );
}

#[test]
fn marked_calls_jump_from_frames_unless_they_pass_a_local() {
    let source = include_str!("../fixtures/tail_marker_frames.ll");
    let asm = driver::compile_llvm(source, &Options::default())
        .unwrap()
        .into_utf8()
        .unwrap();
    assert_eq!(asm.matches("jmp\tfill@PLT").count(), 4, "{asm}");
    assert_eq!(asm.matches("callq\tread_first@PLT").count(), 2, "{asm}");
}

#[test]
fn abnormal_edge_keeps_a_marked_call_in_the_frame() {
    let source = r#"target triple = "x86_64-unknown-linux-gnu"
declare i32 @vfork() returns_twice
declare i32 @child(ptr, ptr)
declare void @use(ptr)
define i32 @spawn(ptr %path, ptr %argv) noinline {
  %b = alloca [64 x i8]
  call void @use(ptr %b)
  %pid = call i32 @vfork() returns_twice
  %z = icmp eq i32 %pid, 0
  br i1 %z, label %c, label %p
c:
  %r = tail call i32 @child(ptr %path, ptr %argv)
  ret i32 %r
p:
  ret i32 %pid
}
"#;
    for (ir, transfer) in [
        (source.to_owned(), "callq\tchild@PLT"),
        (source.replace(" returns_twice", ""), "jmp\tchild@PLT"),
    ] {
        let asm = driver::compile_llvm(ir, &Options::default())
            .unwrap()
            .into_utf8()
            .unwrap();
        assert!(asm.contains(transfer), "{asm}");
    }
}

/// Python 87521cd93 is ahead of the submodule pin. Its five assembly
/// cases cover both removable masks and masks observed by other readers.
#[test]
fn odd_width_reversals() {
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .args([
            "--start-after=isel.llvm2mir.llvm2mir",
            "--asm=body",
            "--check-regalloc",
            "--verify-each",
            "--check",
            "tests/fixtures/odd_byte_swap_asm.mi",
        ])
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
}

/// Neither an unchanged tied input nor the accumulator on a successful
/// cmpxchg has necessarily been written as a 32-bit register. Exercise the
/// baseline BSF/BSR tied fallback on zero with the same dirty input.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn narrow_results_with_dirty_upper_bits() {
    use std::process::Command;
    let source = r#"target triple = "x86_64-unknown-linux-gnu"
declare i32 @llvm.cttz.i32(i32, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
define i64 @barrier(i32 %x) {
  %v = call i32 asm "", "=r,0"(i32 %x)
  %z = zext i32 %v to i64
  ret i64 %z
}
define i64 @exchange(ptr %p, i64 %x) {
  %v = call i32 asm "movq $1, ${0:q}", "={eax},r"(i64 %x)
  %pair = cmpxchg ptr %p, i32 %v, i32 42 seq_cst seq_cst
  %old = extractvalue {i32, i1} %pair, 0
  %z = zext i32 %old to i64
  ret i64 %z
}
define i64 @leading(i32 %x) {
  %v = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  %z = zext i32 %v to i64
  ret i64 %z
}
define i64 @trailing(i32 %x) {
  %v = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  %z = zext i32 %v to i64
  ret i64 %z
}
"#;
    let mut assembly = driver::compile_llvm(source, &Options::default())
        .unwrap()
        .to_text();
    assembly.push_str(
        r#"
.text
.globl main
main:
    subq $8, %rsp
    movabsq $0x1234567800000007, %rdi
    call barrier
    cmpq $7, %rax
    jne .Lbad
    movl $7, (%rsp)
    movq %rsp, %rdi
    movabsq $0x1234567800000007, %rsi
    call exchange
    cmpq $7, %rax
    jne .Lbad
    cmpl $42, (%rsp)
    jne .Lbad
    movabsq $0x1234567800000000, %rdi
    call leading
    cmpq $32, %rax
    jne .Lbad
    movabsq $0x1234567800000000, %rdi
    call trailing
    cmpq $32, %rax
    jne .Lbad
    xorl %eax, %eax
    jmp .Lend_test
.Lbad:
    movl $1, %eax
.Lend_test:
    addq $8, %rsp
    ret
"#,
    );
    let dir = std::env::temp_dir().join(format!("dirty-results-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let file = dir.join("test.s");
    let exe = dir.join("test");
    std::fs::write(&file, &assembly).unwrap();
    assert!(
        Command::new("cc")
            .arg(file)
            .arg("-o")
            .arg(&exe)
            .status()
            .unwrap()
            .success()
    );
    let status = Command::new(exe).status().unwrap();
    std::fs::remove_dir_all(dir).unwrap();
    assert!(status.success(), "{assembly}");
}
