use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};
fn source(callback: &str) -> String {
    format!(
        "declare ptr @callee()\ndeclare ptr @{callback}(ptr)\ndefine ptr @f(ptr %p) {{ %same = icmp eq ptr %p, %p\n %r = call ptr @callee() [\"clang.arc.attachedcall\"(ptr @{callback})]\n ret ptr %r }}\n"
    )
}
fn call(module: &Module) -> InstructionId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .find(|&id| module.instruction(id).unwrap().opcode == Opcode::Call)
        .unwrap()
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
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let printed = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&printed).unwrap()).unwrap(),
        printed
    );
    printed
}

#[test]
fn native_constructor_identities_resolve_all_callback_names_without_mutating_queries() {
    for name in [
        "objc_retainAutoreleasedReturnValue",
        "objc_unsafeClaimAutoreleasedReturnValue",
        "llvm.objc.retainAutoreleasedReturnValue",
        "llvm.objc.unsafeClaimAutoreleasedReturnValue",
    ] {
        let mut module = llvm_parse::parse_module(source(name)).unwrap();
        let original = stable(&module);
        let id = call(&module);
        let slot = module.instruction(id).unwrap().bundle_inputs(0).unwrap()[0];
        let base = module.operand(slot).unwrap().value.unwrap();
        let ValueKind::Function(expected) = module.value(base).unwrap().kind else {
            panic!()
        };
        let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
        let first = gep(&mut module, base, zero);
        let bitcast = module
            .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, base)
            .unwrap();
        let mut chain = first;
        for address_space in [1, 2, 0] {
            chain = module
                .add_cast_constant(
                    Type::Pointer { address_space },
                    Opcode::AddrSpaceCast,
                    chain,
                )
                .unwrap();
        }
        let chain = gep(&mut module, chain, zero);
        for root in [first, bitcast, chain] {
            module.set_operand(slot, root).unwrap();
            let before = format!("{module:?}");
            assert_eq!(module.call_arc_attached_function(id), Ok(Some(expected)));
            assert_eq!(format!("{module:?}"), before);
            assert_eq!(stable(&module), original);
            assert_eq!(module.operand(slot).unwrap().value, Some(root));
        }
    }
}

#[test]
fn invalid_callback_links_indices_and_names_fail_before_changing_graph_or_hints() {
    let mut module =
        llvm_parse::parse_module(source("objc_retainAutoreleasedReturnValue")).unwrap();
    let id = call(&module);
    let slot = module.instruction(id).unwrap().bundle_inputs(0).unwrap()[0];
    let base = module.operand(slot).unwrap().value.unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let null = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    let root = gep(&mut module, base, zero);
    let index = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[1];
    module.set_operand(slot, root).unwrap();
    let (f, data) = module
        .functions()
        .find(|(_, f)| !f.blocks().is_empty())
        .unwrap();
    let arg = data.arguments()[0];
    let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(arg))
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(slot, null),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_operand(index, one),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(
        module.set_name(base, Some("not_a_callback".into())),
        Err(IrError::InvalidIntrinsicUse)
    );
    assert_eq!(format!("{module:?}"), before);
    assert!(module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn callback_queries_distinguish_absent_malformed_foreign_and_staged_bundles() {
    let name = "objc_retainAutoreleasedReturnValue";
    let original = source(name);
    let bundle = format!("[\"clang.arc.attachedcall\"(ptr @{name})]");
    for replacement in [
        "[\"clang.arc.attachedcall\"(ptr null)]".into(),
        "[\"clang.arc.attachedcall\"()]".into(),
        format!(
            "[\"clang.arc.attachedcall\"(ptr @{name}), \"clang.arc.attachedcall\"(ptr @{name})]"
        ),
    ] {
        let module =
            llvm_parse::parse_module_unverified(original.replace(&bundle, &replacement)).unwrap();
        let before = format!("{module:?}");
        assert_eq!(
            module.call_arc_attached_function(call(&module)),
            Err(IrError::InvalidCall)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.verify().is_err());
    }
    let other = llvm_parse::parse_module(&original).unwrap();
    let mut module = llvm_parse::parse_module(&original).unwrap();
    let id = call(&module);
    assert_eq!(
        module.call_arc_attached_function(call(&other)),
        Err(IrError::ForeignHandle)
    );
    let slot = module.instruction(id).unwrap().bundle_inputs(0).unwrap()[0];
    let base = module.clear_operand(slot).unwrap().unwrap();
    assert_eq!(
        module.call_arc_attached_function(id),
        Err(IrError::BrokenLink)
    );
    let properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    module.set_call_properties(id, properties).unwrap();
    module.set_operand(slot, base).unwrap();
    let mut properties = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    properties.operand_bundles.clear();
    let callee = module
        .operand(
            module
                .instruction(id)
                .unwrap()
                .call_operands()
                .unwrap()
                .callee,
        )
        .unwrap()
        .value
        .unwrap();
    module
        .set_call_properties_and_operands(id, properties, &[callee])
        .unwrap();
    assert_eq!(module.call_arc_attached_function(id), Ok(None));
    stable(&module);
}
