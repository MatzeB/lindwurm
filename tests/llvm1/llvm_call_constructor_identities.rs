use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .filter(|&id| module.instruction(id).unwrap().opcode.is_call_like())
        .collect()
}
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
fn wrap(module: &mut Module, input: ValueId) -> ValueId {
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let mut result = gep(module, input, zero);
    for address_space in [1, 2, 0] {
        result = module
            .add_cast_constant(
                Type::Pointer { address_space },
                Opcode::AddrSpaceCast,
                result,
            )
            .unwrap();
    }
    result = module
        .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, result)
        .unwrap();
    gep(module, result, zero)
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

fn exercise(source: &str) {
    let mut module = llvm_parse::parse_module(source).unwrap();
    let original = stable(&module);
    let ids = calls(&module);
    let mut expected = vec![];
    for &id in &ids {
        expected.push((
            module.called_function(id).unwrap(),
            module.call_returned_argument(id).unwrap(),
            module.call_behavior(id).unwrap(),
            module.call_memory_effects(id).unwrap(),
            module.instruction_is_convergent(id).unwrap(),
            module.convergence_control(id).unwrap(),
        ));
    }
    for &id in &ids {
        let slot = module
            .instruction(id)
            .unwrap()
            .call_operands()
            .unwrap()
            .callee;
        let input = module.operand(slot).unwrap().value.unwrap();
        // Preserve genuinely indirect calls/inline assembly and nondefault AS.
        if !matches!(module.value(input).unwrap().kind, ValueKind::Function(_))
            || module.value(input).unwrap().ty != TypeRef::PTR
        {
            continue;
        }
        let root = wrap(&mut module, input);
        assert_eq!(module.strip_constant_identities(root), Ok(input));
        module.set_operand(slot, root).unwrap();
    }
    let snapshot = format!("{module:?}");
    for (id, expected) in ids.into_iter().zip(expected) {
        assert_eq!(
            (
                module.called_function(id).unwrap(),
                module.call_returned_argument(id).unwrap(),
                module.call_behavior(id).unwrap(),
                module.call_memory_effects(id).unwrap(),
                module.instruction_is_convergent(id).unwrap(),
                module.convergence_control(id).unwrap()
            ),
            expected
        );
    }
    assert_eq!(format!("{module:?}"), snapshot);
    // Constructing native identities invalidates only source use-list hints.
    let without_hints = |text: String| {
        text.lines()
            .filter(|line| !line.trim_start().starts_with("uselistorder"))
            .collect::<Vec<_>>()
            .join("\n")
    };
    assert_eq!(without_hints(stable(&module)), without_hints(original));
}

#[test]
fn native_call_identities_preserve_return_memory_control_and_parameter_queries() {
    exercise(
        "declare ptr @identity(ptr returned readonly) nounwind willreturn memory(none)\ndefine ptr @f(ptr %p) { %r = call ptr @identity(ptr %p)\n ret ptr %r }",
    );
    exercise(include_str!("../fixtures/control_effects.ll"));
    exercise(include_str!("../fixtures/memory_queries.ll"));
}

#[test]
fn native_call_identities_preserve_frame_swift_and_noalias_protocols() {
    exercise(include_str!("../fixtures/preallocated_protocol.ll"));
    exercise(include_str!("../fixtures/swift_error.ll"));
    exercise(include_str!(
        "../fixtures/noalias_declaration_domination.ll"
    ));
    exercise(
        "declare token @llvm.experimental.convergence.entry()\ndefine void @f() convergent { %t = call token @llvm.experimental.convergence.entry()\n ret void }",
    );
}

#[test]
fn signature_mismatches_keep_function_effects_but_do_not_inherit_parameter_attributes() {
    let mut module = llvm_parse::parse_module("declare ptr @identity(ptr returned readonly) nounwind willreturn memory(none)\ndefine i32 @f(i64 %x) { %r = call i32 @identity(i64 %x)\n ret i32 %r }").unwrap();
    let call = calls(&module)[0];
    let target = value(&module, "identity");
    let root = wrap(&mut module, target);
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.set_operand(slot, root).unwrap();
    assert_eq!(module.called_function(call), Ok(None));
    assert_eq!(module.call_returned_argument(call), Ok(None));
    assert_eq!(
        module.call_argument_has_attribute(call, 0, AttributeKind::ReadOnly),
        Ok(false)
    );
    assert!(module.call_behavior(call).unwrap().will_return);
    assert!(module.call_behavior(call).unwrap().no_unwind);
    assert_eq!(module.call_memory_effects(call), Ok(MemoryEffects::none()));
    stable(&module);
}

#[test]
fn identity_queries_follow_current_links_and_stop_at_nonidentity_roots() {
    let mut module = llvm_parse::parse_module("declare void @pure() nounwind willreturn memory(none)\ndefine void @f() { call void @pure()\n ret void }").unwrap();
    let call = calls(&module)[0];
    let target = value(&module, "pure");
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let root = gep(&mut module, target, zero);
    let index = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[1];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.set_operand(slot, root).unwrap();
    assert_eq!(
        module.called_function(call),
        Ok(Some(function(&module, "pure")))
    );
    module.set_operand(index, one).unwrap();
    let snapshot = format!("{module:?}");
    assert_eq!(module.strip_constant_identities(root), Ok(root));
    assert_eq!(module.called_function(call), Ok(None));
    assert_eq!(module.call_behavior(call), Ok(CallBehavior::default()));
    assert_eq!(
        module.call_memory_effects(call),
        Ok(MemoryEffects::unknown())
    );
    assert_eq!(format!("{module:?}"), snapshot);
    stable(&module);
    module.set_operand(index, zero).unwrap();
    assert_eq!(module.strip_constant_identities(root), Ok(target));
    assert!(module.instruction_is_removable_if_unused(call).unwrap());
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut module),
        Ok(1)
    );
    assert!(calls(&module).is_empty());
    stable(&module);
}

#[test]
fn folded_callees_do_not_hide_parameter_or_protocol_rename_edits() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/preallocated_protocol.ll")).unwrap();
    for id in calls(&module) {
        let slot = module
            .instruction(id)
            .unwrap()
            .call_operands()
            .unwrap()
            .callee;
        let input = module.operand(slot).unwrap().value.unwrap();
        let root = wrap(&mut module, input);
        module.set_operand(slot, root).unwrap();
    }
    let take = function(&module, "take");
    let setup = value(&module, "llvm.call.preallocated.setup");
    let snapshot = format!("{module:?}");
    assert_eq!(
        module.set_argument_attributes(take, 1, vec![]),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(
        module.set_name(setup, Some("llvm.unknown.setup".into())),
        Err(IrError::InvalidPreallocated)
    );
    assert_eq!(format!("{module:?}"), snapshot);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn native_identity_query_validates_ownership_and_preserves_nonconstant_values() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("ordinary", Type::Void, false, true)
        .unwrap();
    let target = module.function(f).unwrap().value;
    let root = wrap(&mut module, target);
    let snapshot = format!("{module:?}");
    assert_eq!(module.strip_constant_identities(root), Ok(target));
    assert_eq!(module.strip_constant_identities(target), Ok(target));
    assert_eq!(format!("{module:?}"), snapshot);
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 0).unwrap();
    assert_eq!(
        module.strip_constant_identities(foreign),
        Err(IrError::ForeignHandle)
    );
    let base_slot = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    let previous = module.clear_operand(base_slot).unwrap().unwrap();
    let snapshot = format!("{module:?}");
    assert_eq!(
        module.strip_constant_identities(root),
        Err(IrError::BrokenLink)
    );
    assert_eq!(format!("{module:?}"), snapshot);
    module.set_operand(base_slot, previous).unwrap();
    stable(&module);
}

#[test]
fn pending_constant_callees_allow_staged_property_edits_but_queries_report_missing_links() {
    let mut module = llvm_parse::parse_module(
        "declare void @target()\ndefine void @f() { call void @target()\n ret void }",
    )
    .unwrap();
    let call = calls(&module)[0];
    let target = value(&module, "target");
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let root = gep(&mut module, target, zero);
    let base = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    let callee = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.set_operand(callee, root).unwrap();
    module.clear_operand(base).unwrap();
    let properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    assert_eq!(module.called_function(call), Err(IrError::BrokenLink));
    module.set_call_properties(call, properties).unwrap();
    module.set_operand(base, target).unwrap();
    stable(&module);
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/preallocated_protocol.ll")).unwrap();
    let ids = calls(&module);
    let setup = ids[0];
    let callee = module
        .instruction(setup)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let target = module.operand(callee).unwrap().value.unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let root = gep(&mut module, target, zero);
    let base = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    module.set_operand(callee, root).unwrap();
    module.clear_operand(base).unwrap();
    let properties = module
        .instruction(ids[3])
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    module.set_call_properties(ids[3], properties).unwrap();
    assert!(module.verify().is_err());
    module.set_operand(base, target).unwrap();
    stable(&module);
}
