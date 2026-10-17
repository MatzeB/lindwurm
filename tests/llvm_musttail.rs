use llparse::llvm_ir::{IrError, Opcode, Type};
use llparse::{llvm_parse, llvm_print};

fn check(source: &str, valid: bool) {
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(
        module.verify(),
        if valid {
            Ok(())
        } else {
            Err(IrError::InvalidCall)
        },
        "{source}"
    );
    assert_eq!(llvm_parse::parse_module(source).is_ok(), valid, "{source}");
    if valid {
        let text = llvm_print::print_module(&module).unwrap();
        assert_eq!(
            llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
            text
        );
    }
}

#[test]
fn return_sequence_requires_the_call_result_or_undefined_return() {
    for (suffix, valid) in [
        ("ret i32 %r", true),
        ("ret i32 undef", true),
        ("ret i32 poison", true),
        ("%cast = bitcast i32 %r to i32\nret i32 %cast", true),
        ("ret i32 %x", false),
        ("ret i32 7", false),
        ("%unused = add i32 %x, 1\nret i32 %r", false),
        ("%cast = bitcast i32 %x to i32\nret i32 %cast", false),
        ("%cast = bitcast i32 %r to i32\nret i32 %r", false),
        ("br label %exit\nexit:\nret i32 %r", false),
    ] {
        check(
            &format!(
                "declare i32 @g(i32)\ndefine i32 @f(i32 %x) {{\nentry:\n%r = musttail call i32 @g(i32 %x)\n{suffix}\n}}\n"
            ),
            valid,
        );
    }
    check(
        "declare void @g()\ndefine void @f() {\nentry:\nmusttail call void @g()\nret void\n}\n",
        true,
    );
    check(
        "define i32 @f(i32 %x) {\nentry:\n%r = musttail call i32 asm \"\", \"=r,r\"(i32 %x)\nret i32 %r\n}\n",
        false,
    );
}

#[test]
fn prototypes_compare_caller_with_call_site_and_keep_intrinsic_exception() {
    for (caller_arguments, callee_arguments, valid) in [
        ("i32 %x", "i32 %x", true),
        ("i32 %x, i32 %y", "i32 %x", false),
        ("i32 %x", "i32 %x, i32 0", false),
        ("i64 %x", "i32 0", false),
        ("ptr %x", "ptr %x", true),
        ("ptr addrspace(1) %x", "ptr null", false),
    ] {
        check(
            &format!(
                "define i32 @f({caller_arguments}) {{\nentry:\n%r = musttail call i32 @f({callee_arguments})\nret i32 %r\n}}\n"
            ),
            valid,
        );
    }
    // Opaque-pointer calls own their prototype even when the declaration differs.
    check(
        "declare i64 @g(ptr)\ndefine i32 @f(i32 %x) {\nentry:\n%r = musttail call i32 @g(i32 %x)\nret i32 %r\n}\n",
        true,
    );
    check(
        "declare i64 @g(i32)\ndefine i32 @f(i32 %x) {\nentry:\n%r = musttail call i64 @g(i32 %x)\nret i32 undef\n}\n",
        false,
    );
    check(
        "declare i32 @llvm.test(i32, i32)\ndefine i32 @f(i32 %x) {\nentry:\n%r = musttail call i32 @llvm.test(i32 %x, i32 0)\nret i32 %r\n}\n",
        true,
    );
    check(
        "declare i32 @llvm.test(i32)\ndefine i32 @f(i32 %x) {\nentry:\n%r = musttail call i32 @llvm.test(i32 %x, i32 0)\nret i32 %r\n}\n",
        false,
    );
    check(
        "declare void @g(...)\ndefine void @f() {\nentry:\nmusttail call void (...) @g()\nret void\n}\n",
        false,
    );
    check(
        "declare void @g()\ndefine void @f(...) {\nentry:\nmusttail call void @g()\nret void\n}\n",
        false,
    );
    check(
        "declare void @g(i32, ...)\ndefine void @f(i32 %x, ...) {\nentry:\nmusttail call void (i32, ...) @g(i32 %x, ...)\nret void\n}\n",
        true,
    );
}

#[test]
fn abi_attributes_compare_payloads_as_sets_and_align_only_with_byval_or_byref() {
    for (caller, call, valid) in [
        ("byval(i32) align 8", "align 8 byval(i32)", true),
        ("byval(i32) align 8", "byval(i32) align 4", false),
        ("byref(i32) align 8", "byref(i32) align 4", false),
        ("byval(i32)", "byval(i64)", false),
        ("byval(i32)", "", false),
        ("align 8", "align 4", true),
        ("nonnull", "", true),
        ("inreg", "", false),
        ("alignstack(8)", "alignstack(16)", false),
        ("swiftself", "swiftself", true),
        ("swifterror", "", false),
    ] {
        check(
            &format!(
                "declare void @g(ptr)\ndefine void @f(ptr {caller} %x) {{\nentry:\nmusttail call void @g(ptr {call} %x)\nret void\n}}\n"
            ),
            valid,
        );
    }
}

#[test]
fn tail_conventions_relax_parameters_but_restrict_abi_and_variadic_signatures() {
    for convention in ["tailcc", "swifttailcc", "cc 18", "cc 20"] {
        for (attribute, valid) in [
            ("", true),
            ("byval(i32)", true),
            ("swiftself", true),
            ("inreg", false),
            ("inalloca(i32)", false),
            ("swifterror", false),
            ("preallocated(i32)", false),
            ("byref(i32)", false),
        ] {
            check(
                &format!(
                    "declare {convention} void @g(ptr)\ndefine {convention} void @f(i32 %y, ptr {attribute} %x) {{\nentry:\nmusttail call {convention} void @g(ptr %x)\nret void\n}}\n"
                ),
                valid,
            );
            check(
                &format!(
                    "declare {convention} void @g(ptr)\ndefine {convention} void @f(ptr %x) {{\nentry:\nmusttail call {convention} void @g(ptr {attribute} %x)\nret void\n}}\n"
                ),
                valid,
            );
        }
        check(
            &format!(
                "declare {convention} void @g(...)\ndefine {convention} void @f(...) {{\nentry:\nmusttail call {convention} void (...) @g(...)\nret void\n}}\n"
            ),
            false,
        );
    }
}

#[test]
fn native_edits_can_stage_and_repair_an_invalid_sequence_without_replacing_handles() {
    let mut module = llvm_parse::parse_module("declare i32 @g(i32)\ndefine i32 @f(i32 %x) {\nentry:\n%r = musttail call i32 @g(i32 %x)\nret i32 %r\n}\n").unwrap();
    let function = module.functions().find(|(_, f)| !f.declaration).unwrap().0;
    let block = module.function(function).unwrap().blocks()[0];
    let ids = module.block(block).unwrap().instructions().to_vec();
    let ret_slot = module.instruction(ids[1]).unwrap().operands()[0];
    let result = module.instruction(ids[0]).unwrap().result.unwrap();
    let replacement = module.add_literal_constant(Type::Integer(32), "3").unwrap();
    module.set_operand(ret_slot, replacement).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidCall));
    assert!(llvm_print::print_module(&module).is_err());
    module.set_operand(ret_slot, result).unwrap();
    module.verify().unwrap();
    assert_eq!(module.block(block).unwrap().instructions(), ids);
    assert_eq!(module.instruction(ids[0]).unwrap().opcode, Opcode::Call);
}
