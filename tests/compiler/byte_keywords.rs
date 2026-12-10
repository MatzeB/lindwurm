//! Python's `test/x86/emit/cg.byte_keyword_errors.t` and `test/debuginfo/cg.debug_bytes.t`:
//! keyword strings that are not UTF-8 are diagnosed, and debug information keeps its bytes.
use llparse::bytes::ByteStrExt;
use llparse::driver::{self, Options};

fn error(llvm: &str) -> String {
    driver::compile_llvm(llvm, &Options::default())
        .unwrap_err()
        .to_string()
}

#[test]
fn keyword_bytes_that_are_no_utf8_are_diagnosed() {
    let asm = |naked: &str| {
        format!(
            "define void @f() {naked}{{\n  call void asm sideeffect \"\", \"\\FF\"()\n  ret void\n}}\n"
        )
    };
    for naked in ["", "naked "] {
        assert_eq!(
            error(&asm(naked)),
            "invalid inline asm constraint string: expected UTF-8"
        );
    }
    let constrained = |rounding: &str, exceptions: &str| {
        format!(
            "declare double @llvm.experimental.constrained.fadd.f64(double, double, metadata, metadata)\n\
             define double @rounding(double %a) {{\n  \
             %r = call double @llvm.experimental.constrained.fadd.f64(double %a, double 1.0, \
             metadata !\"{rounding}\", metadata !\"{exceptions}\")\n  ret double %r\n}}\n"
        )
    };
    assert_eq!(
        error(&constrained("round.\\FF", "fpexcept.ignore")),
        "invalid constrained FP rounding mode: expected UTF-8"
    );
    assert_eq!(
        error(&constrained("round.tonearest", "fpexcept.\\FF")),
        "invalid constrained FP exception behavior: expected UTF-8"
    );
    assert_eq!(
        error("target triple = \"x86_64-\\FF-linux-gnu\"\ndefine void @f() { ret void }\n"),
        "invalid target triple: expected UTF-8"
    );
    assert_eq!(
        error("target datalayout = \"e-\\FF\"\ndefine void @f() { ret void }\n"),
        "Data layout must be ASCII"
    );
    assert_eq!(
        error("@f = global i32 0, code_model \"\\FF\"\n"),
        "line 1: Invalid code model \"\\FF\""
    );
    assert_eq!(
        error(
            "define void @f() { ret void }\n!llvm.module.flags = !{!0}\n\
             !0 = !{i32 1, !\"stack-protector-guard\\FF\", i32 1}\n"
        ),
        "Unsupported module flag b'stack-protector-guard\\xff'"
    );
}

#[test]
fn mir_target_that_is_no_utf8_is_diagnosed() {
    let mir = b"target triple = \"x86_64-\xff\"\ntarget datalayout = \"e\"\n";
    let message = driver::run_mir(mir, &Options::default())
        .unwrap_err()
        .to_string();
    assert!(
        message.contains("invalid target triple: expected UTF-8"),
        "{message}"
    );
}

const DEBUG: &str = "define void @f() !dbg !5 {\n  ret void, !dbg !8\n}\n\
    !llvm.dbg.cu = !{!0}\n!llvm.module.flags = !{!2}\n\
    !0 = distinct !DICompileUnit(language: DW_LANG_C99, file: !1, producer: \"test\\FE\", \
    emissionKind: FullDebug)\n\
    !1 = !DIFile(filename: \"main.c\", directory: \"/src\"FILE)\n\
    !2 = !{i32 7, !\"Dwarf Version\", i32 5}\n\
    !5 = distinct !DISubprogram(name: \"f\", scope: !1, file: !1, line: 1, scopeLine: 1, \
    type: !6, unit: !0, spFlags: DISPFlagDefinition)\n\
    !6 = !DISubroutineType(types: !7)\n!7 = !{null}\n!8 = !DILocation(line: 1, scope: !5)\n";

fn debug(file: &str) -> String {
    DEBUG.replace("FILE", file)
}

#[test]
fn debug_string_comments_keep_their_bytes() {
    let asm = driver::compile_llvm(
        debug(", checksumkind: CSK_MD5, checksum: \"0123456789abcdef0123456789abcdef\""),
        &Options::default(),
    )
    .unwrap();
    let line = asm
        .split(|&b| b == b'\n')
        .find(|line| line.starts_with(b"\t.asciz\t\"test\\376"))
        .expect("the producer's string");
    let comment = line.splitn(2, |&b| b == b'#').nth(1).unwrap();
    assert!(comment.starts_with(b" test\xfe"), "{}", line.escaped());
}

#[test]
fn file_checksums_must_be_hex_of_their_kind_length() {
    for file in [
        ", checksumkind: CSK_MD5, checksum: \"0123456789abcdef0123456789abcde\\FF\"",
        ", checksumkind: CSK_SHA1, checksum: \"0123\"",
        ", checksumkind: CSK_MD5, checksum: \"\"",
        ", checksum: \"0123456789abcdef0123456789abcdef\"",
        ", checksumkind: CSK_MD5",
    ] {
        assert_eq!(error(&debug(file)), "invalid checksum", "{file}");
    }
    for file in [
        "",
        ", checksumkind: CSK_MD5, checksum: \"0123456789ABCDEF0123456789ABCDEF\"",
        ", checksumkind: CSK_SHA1, checksum: \"0123456789abcdef0123456789abcdef01234567\"",
    ] {
        assert!(driver::compile_llvm(debug(file), &Options::default()).is_ok());
    }
}
