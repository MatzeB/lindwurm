use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn value(module: &Module, name: &str) -> ValueId {
    module.function(function(module, name)).unwrap().value
}
fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}
fn gep(module: &mut Module, base: ValueId, index: ValueId) -> ValueId {
    module
        .add_gep_constant(
            Type::Pointer { address_space: 0 },
            GepProperties {
                source_element_type: TypeRef::I8,
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            },
            vec![base, index],
        )
        .unwrap()
}

#[cfg(debug_assertions)]
#[test]
fn native_namespace_query_and_definition_preflight_preserve_the_context() {
    let mut module = Module::new();
    let intrinsic = module
        .add_function_signature("llvm.unknown", Type::Void, false, true)
        .unwrap();
    let ordinary = module
        .add_function_signature("ordinary", Type::Void, false, true)
        .unwrap();
    assert_eq!(module.is_intrinsic_function(intrinsic), Ok(true));
    assert_eq!(module.is_intrinsic_function(ordinary), Ok(false));
    let mut foreign = Module::new();
    assert_eq!(
        module.is_intrinsic_function(foreign.add_function("foreign")),
        Err(IrError::ForeignHandle)
    );
    let before = format!("{module:?}");
    assert_eq!(
        module.add_function_signature("llvm.body", Type::Void, false, false),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.begin_function_definition(intrinsic, Some("entry".into())),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    let entry = module.begin_function_definition(ordinary, None).unwrap();
    module
        .append_instruction_with_operands(entry, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_name(
            module.function(ordinary).unwrap().value,
            Some("llvm.definition".into())
        ),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn source_distinguishes_direct_callees_from_intrinsic_addresses() {
    let header = "declare void @llvm.donothing()\n";
    for body in [
        "@slot = global ptr @llvm.donothing",
        "define ptr @f() { ret ptr @llvm.donothing }",
        "declare void @sink(ptr)\ndefine void @f() { call void @sink(ptr @llvm.donothing)\n ret void }",
        "define i32 @f() { %v = call i32 @llvm.donothing()\n ret i32 %v }",
        "define void @f() { call void getelementptr (i8, ptr @llvm.donothing, i64 1)()\n ret void }",
    ] {
        assert!(
            llvm_parse::parse_module(format!("{header}{body}\n")).is_err(),
            "{body}"
        );
    }
    assert!(llvm_parse::parse_module("define void @llvm.unknown() { ret void }").is_err());
    for target in [
        "@llvm.donothing",
        "bitcast (ptr @llvm.donothing to ptr)",
        "getelementptr (i8, ptr @llvm.donothing, i64 0)",
    ] {
        stable(
            &llvm_parse::parse_module(format!(
                "{header}define void @f() {{ call void {target}()\n ret void }}\n"
            ))
            .unwrap(),
        );
    }
    stable(
        &llvm_parse::parse_module(
            "declare void @ordinary()\ndefine i32 @f() { %v = call i32 @ordinary()\n ret i32 %v }",
        )
        .unwrap(),
    );
}

#[test]
fn data_edits_and_rauw_roll_back_uses_names_and_active_hints() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\ndeclare void @plain()\n@slot = global ptr @plain\ndeclare void @sink(ptr)\ndefine void @f(ptr %p) { call void @sink(ptr %p)\n call void @sink(ptr %p)\n ret void }\n").unwrap();
    let intrinsic = value(&module, "llvm.donothing");
    let plain = value(&module, "plain");
    let f = function(&module, "f");
    let parameter = module.function(f).unwrap().arguments()[0];
    let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(parameter))
        .unwrap();
    let call = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let argument = module.instruction(call).unwrap().operands()[1];
    let global = module.globals().next().unwrap().0;
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(argument, intrinsic),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.replace_all_uses(plain, intrinsic),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_global_initializer(global, Some(intrinsic)),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_name(plain, Some("llvm.address".into())),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}

#[test]
fn constant_edits_validate_published_roots_and_joint_edits_allow_bypassing_them() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\ndeclare void @plain()\ndefine void @f() { call void @llvm.donothing()\n ret void }").unwrap();
    let intrinsic = value(&module, "llvm.donothing");
    let plain = value(&module, "plain");
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let root = gep(&mut module, intrinsic, zero);
    let index = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[1];
    let f = function(&module, "f");
    let call = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let callee = module.instruction(call).unwrap().operands()[0];
    module.set_operand(callee, root).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(index, one),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_operands(&[(index, one), (callee, plain)])
        .unwrap();
    // An unpublished construction DAG may retain the intrinsic reference.
    stable(&module);
    let global = module
        .add_global_declaration("address", Type::Pointer { address_space: 0 }, false)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_global_initializer(global, Some(root)),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn metadata_accepts_direct_and_cast_references_but_rejects_pointer_arithmetic() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\n!named = !{!0, !1}\n!0 = !{ptr @llvm.donothing}\n!1 = !{ptr addrspace(1) addrspacecast (ptr @llvm.donothing to ptr addrspace(1))}").unwrap();
    let intrinsic = value(&module, "llvm.donothing");
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let root = gep(&mut module, intrinsic, one);
    let slot = module
        .value(intrinsic)
        .unwrap()
        .uses()
        .iter()
        .copied()
        .find(|&slot| {
            matches!(
                module.operand(slot).unwrap().owner,
                OperandOwner::Metadata(_)
            )
        })
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, root),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn annotation_cast_exception_is_rechecked_when_the_receiver_changes() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\ndeclare void @llvm.lifetime.start.p1(i64 immarg, ptr addrspace(1))\ndeclare void @other(i64, ptr addrspace(1))\ndefine void @f() { call void @llvm.lifetime.start.p1(i64 1, ptr addrspace(1) addrspacecast (ptr @llvm.donothing to ptr addrspace(1)))\n ret void }").unwrap();
    let receiver = value(&module, "llvm.lifetime.start.p1");
    let other = value(&module, "other");
    let f = function(&module, "f");
    let call = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let callee = module.instruction(call).unwrap().operands()[0];
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let folded_receiver = gep(&mut module, receiver, zero);
    module.set_operand(callee, folded_receiver).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(callee, other),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_name(receiver, Some("llvm.other".into())),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn address_space_cast_chains_fold_without_changing_the_graph() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("llvm.donothing", Type::Void, false, true)
        .unwrap();
    let original = module.function(f).unwrap().value;
    let mut current = original;
    for address_space in [1, 2, 0] {
        current = module
            .add_cast_constant(
                Type::Pointer { address_space },
                Opcode::AddrSpaceCast,
                current,
            )
            .unwrap();
    }
    let before = format!("{module:?}");
    assert_eq!(
        module.fold_scalar_constant(current),
        Ok(ScalarConstantFold::Value(original))
    );
    assert_eq!(module.materialize_scalar_constant(current), Ok(original));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn invoke_exceptions_are_checked_on_callee_edits_and_renames() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\ndeclare void @llvm.unknown()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality { entry: invoke void @llvm.donothing() to label %normal unwind label %exception\n normal: ret void\n exception: %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp }").unwrap();
    let f = function(&module, "f");
    let call = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let slot = module.instruction(call).unwrap().operands()[0];
    let unknown = value(&module, "llvm.unknown");
    let target = value(&module, "llvm.donothing");
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, unknown),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_name(target, Some("llvm.not_invokable".into())),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn rejected_instruction_construction_does_not_leave_slots_or_uses() {
    let mut module = llvm_parse::parse_module("declare void @llvm.donothing()\ndeclare void @sink(ptr)\ndefine void @f(ptr %p) { call void @sink(ptr %p)\n ret void }").unwrap();
    let f = function(&module, "f");
    let block = module.function(f).unwrap().blocks()[0];
    let call = module.block(block).unwrap().instructions()[0];
    let data = module.instruction(call).unwrap().data().clone();
    let sink = value(&module, "sink");
    let intrinsic = value(&module, "llvm.donothing");
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            block,
            Opcode::Call,
            None,
            data,
            &[sink, intrinsic]
        ),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}
