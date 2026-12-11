// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{Attribute, AttributeKind, IrError, Module, Opcode};
use llparse::{llvm_parse, llvm_print};

fn calls(module: &Module) -> Vec<llparse::llvm_ir::InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .filter(|&id| module.instruction(id).unwrap().opcode.is_call_like())
        .collect()
}

#[cfg(debug_assertions)]
#[test]
fn queries_combine_call_site_and_direct_declaration_attributes() {
    let module = llvm_parse::parse_module(
        "declare i32 @llvm.abs.i32(i32, i1 immarg)\n\
         declare void @sink(ptr nocapture)\n\
         define void @f(ptr %p, ptr %fn) {\n\
         entry:\n\
           %a = call i32 @llvm.abs.i32(i32 -3, i1 true)\n\
           call void @sink(ptr nonnull %p)\n\
           call void %fn(ptr nonnull %p)\n\
           ret void\n}\n",
    )
    .unwrap();
    let ids = calls(&module);
    assert!(
        module
            .call_argument_has_attribute(ids[0], 1, AttributeKind::ImmArg)
            .unwrap()
    );
    assert!(
        !module
            .call_argument_has_attribute(ids[0], 0, AttributeKind::ImmArg)
            .unwrap()
    );
    for kind in [AttributeKind::NoCapture, AttributeKind::NonNull] {
        assert!(module.call_argument_has_attribute(ids[1], 0, kind).unwrap());
    }
    assert!(
        !module
            .call_argument_has_attribute(ids[2], 0, AttributeKind::NoCapture)
            .unwrap()
    );
    assert!(
        module
            .call_argument_has_attribute(ids[2], 0, AttributeKind::NonNull)
            .unwrap()
    );
    assert_eq!(
        module.call_argument_has_attribute(ids[0], 2, AttributeKind::ImmArg),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(
        Module::new().call_argument_has_attribute(ids[0], 0, AttributeKind::ImmArg),
        Err(IrError::ForeignHandle)
    );
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn immediate_constraints_accept_only_literal_scalar_constants() {
    for (ty, operand, valid) in [
        ("i32", "7", true),
        ("i1", "false", true),
        ("float", "1.5", true),
        ("double", "0.0", true),
        ("i32", "zeroinitializer", true),
        ("float", "zeroinitializer", true),
        ("i32", "%x", false),
        ("i32", "undef", false),
        ("i32", "poison", false),
        ("ptr", "null", false),
        ("<2 x i32>", "zeroinitializer", false),
        ("i64", "ptrtoint (ptr @symbol to i64)", false),
    ] {
        let source = format!(
            "@symbol = external global i8\ndeclare void @llvm.test({ty} immarg)\ndefine void @f({ty} %x) {{\nentry:\ncall void @llvm.test({ty} {operand})\nret void\n}}\n"
        );
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        assert_eq!(
            module.verify(),
            if valid {
                Ok(())
            } else {
                Err(IrError::InvalidCall)
            },
            "{source}"
        );
        assert_eq!(llvm_parse::parse_module(&source).is_ok(), valid, "{source}");
    }
}

#[test]
fn call_site_immarg_requires_matching_direct_declaration() {
    for (declaration, callee, valid) in [
        ("declare void @llvm.test(i32 immarg)", "@llvm.test", true),
        ("declare void @ordinary(i32)", "@ordinary", false),
        ("", "%fn", false),
    ] {
        let source = format!(
            "{declaration}\ndefine void @f(ptr %fn) {{\nentry:\ncall void {callee}(i32 immarg 3)\nret void\n}}\n"
        );
        let module = llvm_parse::parse_module_unverified(&source).unwrap();
        assert_eq!(
            module.verify(),
            if valid {
                Ok(())
            } else {
                Err(IrError::InvalidAttribute)
            },
            "{source}"
        );
    }
}

#[test]
fn native_operand_and_declaration_edits_are_rechecked_by_verification() {
    let mut module = llvm_parse::parse_module("declare void @llvm.test(i32)\ndefine void @f(i32 %x) {\nentry:\ncall void @llvm.test(i32 %x)\nret void\n}\n").unwrap();
    let call = calls(&module)[0];
    let callee = module.functions().find(|(_, f)| f.declaration).unwrap().0;
    module
        .set_argument_attributes(callee, 0, vec![Attribute::Flag(AttributeKind::ImmArg)])
        .unwrap();
    assert!(
        module
            .call_argument_has_attribute(call, 0, AttributeKind::ImmArg)
            .unwrap()
    );
    assert_eq!(module.verify(), Err(IrError::InvalidCall));
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .arguments[0];
    let literal = module
        .add_integer_constant(llparse::llvm_ir::Type::Integer(32), 5)
        .unwrap();
    module.set_operand(slot, literal).unwrap();
    module.verify().unwrap();
    let ret = module
        .functions()
        .find(|(_, f)| !f.declaration)
        .unwrap()
        .1
        .blocks()[0];
    let ret = *module.block(ret).unwrap().instructions().last().unwrap();
    assert_eq!(module.instruction(ret).unwrap().opcode, Opcode::Ret);
    assert_eq!(
        module.call_argument_has_attribute(ret, 0, AttributeKind::ImmArg),
        Err(IrError::InvalidCall)
    );
}

#[test]
fn invoke_callbr_and_bundles_use_only_ordinary_argument_positions() {
    for (terminator, inline_asm) in [
        (
            "invoke void (i64, i32, ptr, i32, ...) @llvm.experimental.patchpoint.void(i64 VALUE, i32 0, ptr null, i32 0) [ \"tag\"(i64 %x) ] to label %exit unwind label %unwind",
            false,
        ),
        (
            "callbr void asm sideeffect \"\", \"r,!i\"(i32 immarg VALUE) [ \"tag\"(i32 %x) ] to label %exit [label %other]",
            true,
        ),
    ] {
        for (value, valid) in [("9", true), ("%x", false)] {
            let declaration = if inline_asm {
                "declare void @llvm.test(i32 immarg)"
            } else {
                "declare void @llvm.experimental.patchpoint.void(i64 immarg, i32, ptr, i32, ...)"
            };
            let parameter_type = if inline_asm { "i32" } else { "i64" };
            let source = format!(
                "{declaration}\ndeclare i32 @personality(...)\n\
                 define void @f({parameter_type} %x) personality ptr @personality {{\nentry:\n{}\n\
                 exit:\nret void\nother:\nret void\nunwind:\n\
                 %lp = landingpad {{ptr, i32}} cleanup\nresume {{ptr, i32}} %lp\n}}\n",
                terminator.replace("VALUE", value)
            );
            let module = llvm_parse::parse_module_unverified(&source).unwrap();
            assert_eq!(
                module.verify(),
                if inline_asm {
                    Err(IrError::InvalidAttribute)
                } else if valid {
                    Ok(())
                } else {
                    Err(IrError::InvalidCall)
                },
                "{source}"
            );
            let call = calls(&module)[0];
            assert!(
                module
                    .call_argument_has_attribute(call, 0, AttributeKind::ImmArg)
                    .unwrap()
            );
            assert_eq!(
                module.call_argument_has_attribute(
                    call,
                    if inline_asm { 1 } else { 4 },
                    AttributeKind::ImmArg
                ),
                Err(IrError::InvalidHandle)
            );
        }
    }
}

#[test]
fn declaration_attributes_require_an_exact_call_site_prototype() {
    let source = "declare i32 @llvm.abs.i32(i32, i1 immarg)\n\
        define void @f(i64 %x, i1 %flag) {\nentry:\n\
        %a = call i32 @llvm.abs.i32(i32 1, i1 true)\n\
        %b = call i32 @llvm.abs.i32(i64 %x, i1 %flag)\n\
        ret void\n}\n";
    let module = llvm_parse::parse_module_unverified(source).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidIntrinsicUse));
    let ids = calls(&module);
    assert!(module.called_function(ids[0]).unwrap().is_some());
    assert_eq!(module.called_function(ids[1]), Ok(None));
    assert!(
        !module
            .call_argument_has_attribute(ids[1], 1, AttributeKind::ImmArg)
            .unwrap()
    );
    let explicit = source.replace(
        "@llvm.abs.i32(i64 %x, i1 %flag)",
        "@llvm.abs.i32(i64 %x, i1 immarg %flag)",
    );
    assert_eq!(
        llvm_parse::parse_module_unverified(&explicit)
            .unwrap()
            .verify(),
        Err(IrError::InvalidAttribute)
    );
}

#[test]
fn operand_bundles_weaken_inherited_memory_promises_but_preserve_explicit_ones() {
    for (bundle, readable, writable) in [
        ("", false, false),
        ("[ \"deopt\"(ptr %p) ]", true, false),
        ("[ \"custom\"(ptr %p) ]", true, true),
    ] {
        for (spelling, kind, inherited) in [
            ("readnone", AttributeKind::ReadNone, !readable && !writable),
            ("readonly", AttributeKind::ReadOnly, !writable),
            ("writeonly", AttributeKind::WriteOnly, !readable),
        ] {
            let source = format!(
                "declare void @g(ptr {spelling})\ndefine void @f(ptr %p) {{\nentry:\ncall void @g(ptr %p) {bundle}\ncall void @g(ptr {spelling} %p) {bundle}\nret void\n}}\n"
            );
            let module = llvm_parse::parse_module(&source).unwrap();
            let ids = calls(&module);
            assert_eq!(
                module.call_argument_has_attribute(ids[0], 0, kind),
                Ok(inherited),
                "{source}"
            );
            assert_eq!(
                module.call_argument_has_attribute(ids[1], 0, kind),
                Ok(true),
                "{source}"
            );
        }
    }
}
