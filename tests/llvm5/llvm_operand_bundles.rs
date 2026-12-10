use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{IrError, Module, Opcode, OperandBundle, OperandBundleKind};
use llparse::{llvm_parse, llvm_print};

fn stable(source: &str) -> Module {
    let module = llvm_parse::parse_module(source).unwrap();
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    module
}

fn ordinary(bundle: &str) -> String {
    format!(
        "declare void @g()\ndefine void @f(ptr %fp, i32 %key, i64 %disc) {{\nentry:\n call void %fp() [ {bundle} ]\n ret void\n}}\n"
    )
}

fn rejected(source: &str) {
    rejected_with_error(source, IrError::InvalidCall);
}

fn rejected_with_error(source: &str, expected: IrError) {
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(module.verify(), Err(expected), "{source}");
    assert!(llvm_parse::parse_module(source).is_err());
    assert!(llvm_print::print_module(&module).is_err());
}

#[test]
fn builtins_are_classified_without_closing_the_extension_namespace() {
    for &kind in OperandBundleKind::ALL {
        let bundle = OperandBundle::new(kind, vec![TypeRef::I32]);
        assert_eq!(bundle.kind(), Some(kind));
        assert_eq!(OperandBundleKind::from_tag(kind.tag()), Some(kind));
    }
    let custom = OperandBundle {
        tag: vec![0xff, 0, b'X'],
        input_types: vec![],
    };
    assert_eq!(custom.kind(), None);
    stable(&ordinary(r#""custom"(), "custom"(i32 %key), "\FF\00X"()"#));
    // Case is significant, including for tags resembling built-ins.
    stable(&ordinary(r#""DEOPT"(), "DEOPT"()"#));
}

#[test]
fn builtin_uniqueness_and_cardinality_follow_llvm_callbase_rules() {
    for (tag, inputs) in [
        ("deopt", ""),
        ("gc-transition", "i32 %key"),
        ("gc-live", "ptr %fp"),
        ("cfguardtarget", "ptr %fp"),
        ("ptrauth", "i32 0, i64 %disc"),
        ("kcfi", "i32 42"),
    ] {
        let bundle = format!("\"{tag}\"({inputs})");
        stable(&ordinary(&bundle));
        rejected(&ordinary(&format!("{bundle}, {bundle}")));
    }
    for bundle in [
        r#""cfguardtarget"()"#,
        r#""cfguardtarget"(ptr %fp, ptr %fp)"#,
        r#""ptrauth"()"#,
        r#""ptrauth"(i32 0)"#,
        r#""ptrauth"(i32 0, i64 0, i64 0)"#,
        r#""kcfi"()"#,
        r#""kcfi"(i32 1, i32 2)"#,
        r#""funclet"()"#,
        r#""preallocated"()"#,
        r#""clang.arc.attachedcall"()"#,
    ] {
        rejected(&ordinary(bundle));
    }
    // LLVM imposes only the count here, not a pointer constraint.
    stable(&ordinary(r#""cfguardtarget"(i32 %key)"#));
}

#[test]
fn authentication_keys_require_literal_i32_constants_and_indirect_targets() {
    for bundle in [
        r#""ptrauth"(i32 %key, i64 %disc)"#,
        r#""ptrauth"(i64 0, i64 %disc)"#,
        r#""ptrauth"(i32 0, i32 %key)"#,
        r#""ptrauth"(i32 undef, i64 0)"#,
        r#""kcfi"(i32 poison)"#,
        r#""kcfi"(i32 %key)"#,
        r#""kcfi"(i64 42)"#,
    ] {
        rejected(&ordinary(bundle));
    }
    for key in ["0", "-1", "zeroinitializer"] {
        stable(&ordinary(&format!(
            "\"ptrauth\"(i32 {key}, i64 %disc), \"kcfi\"(i32 {key})"
        )));
    }
    let source =
        ordinary(r#""ptrauth"(i32 1, i64 0)"#).replace("call void %fp()", "call void @g()");
    rejected(&source);
    // LLVM getCalledFunction is None when the call-site prototype differs.
    stable(&source.replace("declare void @g()", "declare void @g(i32)"));
}

#[test]
fn funclet_and_preallocated_bundles_require_the_right_producers() {
    let source = r#"declare void @g()
declare i32 @personality(...)
define void @f() personality ptr @personality {
entry:
 invoke void @g() to label %exit unwind label %cleanup
cleanup:
 %pad = cleanuppad within none []
 call void @g() [ "funclet"(token %pad) ]
 cleanupret from %pad unwind to caller
exit:
 ret void
}
"#;
    stable(source);
    rejected(&source.replace(
        r#""funclet"(token %pad)"#,
        r#""funclet"(token %pad), "funclet"(token %pad)"#,
    ));
    rejected(&ordinary(r#""funclet"(ptr %fp)"#));
    let source = r#"declare token @llvm.call.preallocated.setup(i32)
declare token @llvm.test.other(i32)
declare void @g(ptr preallocated(i32))
define void @f(ptr %p) {
entry:
 %setup = call token @llvm.call.preallocated.setup(i32 1)
 call void @g(ptr %p) [ "preallocated"(token %setup) ]
 ret void
}
"#;
    stable(source);
    // Intrinsic schema validation is separate; a spoofed name with a non-token
    // return must not satisfy this bundle's producer contract.
    rejected_with_error(
        &source.replace("token", "i32"),
        IrError::InvalidPreallocated,
    );
    rejected(&source.replace(
        "%setup = call token @llvm.call.preallocated.setup",
        "%setup = call token @llvm.test.other",
    ));
    rejected(&source.replace(
        r#""preallocated"(token %setup)"#,
        r#""preallocated"(token %setup), "preallocated"(token %setup)"#,
    ));
}

#[test]
fn attachedcall_checks_the_objc_function_and_pointer_or_noreturn_result() {
    let source = r#"declare ptr @g()
declare ptr @objc_retainAutoreleasedReturnValue(ptr)
define void @f() {
entry:
 %p = call ptr @g() [ "clang.arc.attachedcall"(ptr @objc_retainAutoreleasedReturnValue) ]
 ret void
}
"#;
    for name in [
        "objc_retainAutoreleasedReturnValue",
        "objc_unsafeClaimAutoreleasedReturnValue",
        "llvm.objc.retainAutoreleasedReturnValue",
        "llvm.objc.unsafeClaimAutoreleasedReturnValue",
    ] {
        stable(&source.replace("objc_retainAutoreleasedReturnValue", name));
    }
    rejected(&source.replace("objc_retainAutoreleasedReturnValue", "other"));
    rejected(&source.replace("ptr @objc_retainAutoreleasedReturnValue)", "ptr null)"));
    rejected(
        &source
            .replace("ptr @g()", "i32 @g()")
            .replace("call ptr @g()", "call i32 @g()"),
    );
    let void = source
        .replace("declare ptr @g()", "declare void @g()")
        .replace("%p = call ptr @g()", "call void @g()");
    rejected(&void);
    stable(&void.replace("declare void @g()", "declare void @g() noreturn"));
    // Function attributes inherit through a mismatching call-site prototype,
    // unlike getCalledFunction identity used for intrinsic classification.
    stable(&void.replace("declare void @g()", "declare void @g(i32) noreturn"));
    stable(
        &void
            .replace("declare void @g()", "declare void @g() noreturn")
            .replace("call void @g()", "call void bitcast (ptr @g to ptr)()"),
    );
    stable(&void.replace("call void @g() [", "call void @g() noreturn ["));
    stable(
        &(void.replace("declare void @g()", "declare void @g() #0")
            + "attributes #0 = { noreturn }\n"),
    );
}

#[test]
fn staged_bundle_edits_are_checked_at_verified_boundaries() {
    let mut module = stable(&ordinary(r#""kcfi"(i32 7)"#));
    let call = module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .find(|&i| module.instruction(i).unwrap().opcode == Opcode::Call)
        .unwrap();
    let slot = module.instruction(call).unwrap().bundle_inputs(0).unwrap()[0];
    let key = module
        .functions()
        .find(|(_, f)| f.arguments().len() == 3)
        .unwrap()
        .1
        .arguments()[1];
    let original = module.operand(slot).unwrap().value.unwrap();
    module.set_operand(slot, key).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidCall));
    assert!(llvm_print::print_module(&module).is_err());
    module.set_operand(slot, original).unwrap();
    module.verify().unwrap();
    llvm_print::print_module(&module).unwrap();
}

#[test]
fn convergence_bundles_require_one_control_intrinsic_token() {
    let source = r#"declare token @llvm.experimental.convergence.anchor() convergent
 declare token @llvm.test.other()
 declare void @g() convergent
 define void @f() convergent {
 entry:
 %token = call token @llvm.experimental.convergence.anchor()
 call void @g() [ "convergencectrl"(token %token) ]
 ret void
 }
 "#;
    stable(source);
    rejected(&source.replace(
        "%token = call token @llvm.experimental.convergence.anchor()",
        "%token = call token @llvm.test.other()",
    ));
    rejected(&source.replace(
        r#""convergencectrl"(token %token)"#,
        r#""convergencectrl"()"#,
    ));
    rejected(&source.replace(
        r#""convergencectrl"(token %token)"#,
        r#""convergencectrl"(token %token), "convergencectrl"(token %token)"#,
    ));
    rejected(&ordinary(r#""convergencectrl"(i32 %key)"#));
}
