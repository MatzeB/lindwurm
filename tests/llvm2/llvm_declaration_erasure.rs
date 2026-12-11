// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{
    CallingConvention, FunctionDataKind, FunctionId, IrError, MetadataAsValueData, Module,
    OperandOwner, Type, UseListTarget,
};
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn deleting_a_declaration_retires_arguments_items_names_and_preserves_surviving_ids() {
    let mut module = llvm_parse::parse_module("declare i32 @old(i32 %a, ptr %b) #0\ndeclare void @keep() #0\ndefine void @body() {\nentry:\n ret void\n}\nattributes #0 = { nounwind }\n").unwrap();
    let old = function(&module, "old");
    let data = module.function(old).unwrap();
    let value = data.value;
    let args = data.arguments().to_vec();
    let keep = function(&module, "keep");
    let body = function(&module, "body");
    module.erase_function_declaration(old).unwrap();
    assert!(module.named_global(b"old").is_none());
    assert!(matches!(module.function(old), Err(IrError::InvalidHandle)));
    for value in std::iter::once(value).chain(args) {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
        assert!(matches!(
            module.value_name(value),
            Err(IrError::InvalidHandle)
        ));
        assert!(!module.values().any(|(id, _)| id == value));
    }
    assert_eq!(
        module.functions().map(|(id, _)| id).collect::<Vec<_>>(),
        [keep, body]
    );
    assert_eq!(
        module.set_function_calling_convention(old, CallingConvention::C),
        Err(IrError::InvalidHandle)
    );
    let text = stable(&module);
    assert!(!text.contains("@old"));
    assert!(text.contains("attributes #0 = { nounwind }"));
    let fresh = module
        .add_function_signature("old", Type::Integer(32), false, true)
        .unwrap();
    assert_ne!(fresh, old);
    assert_eq!(
        module
            .name_str(module.function(fresh).unwrap().value)
            .unwrap(),
        Some("old")
    );
    module
        .add_argument(fresh, Type::Integer(32), Some("new".into()))
        .unwrap();
    assert_eq!(
        module.functions().map(|(id, _)| id).collect::<Vec<_>>(),
        [keep, body, fresh]
    );
    module.bind_type_names().unwrap();
    stable(&module);
}

#[test]
fn callers_can_retarget_then_remove_orphaned_constant_users_before_retiring_the_old_symbol() {
    let mut module = llvm_parse::parse_module("declare i32 @old(i32)\ndeclare i32 @new(i32)\ndefine i32 @caller(i32 %x) {\nentry:\n %v = call i32 @old(i32 %x)\n ret i32 %v\n}\n").unwrap();
    let old = function(&module, "old");
    let new = function(&module, "new");
    let caller = function(&module, "caller");
    let old_value = module.function(old).unwrap().value;
    let new_value = module.function(new).unwrap().value;
    let call = module
        .block(module.function(caller).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let result = module.instruction(call).unwrap().result.unwrap();
    let slots = module.instruction(call).unwrap().operands().to_vec();
    assert_eq!(
        module.erase_function_declaration(old),
        Err(IrError::LiveUses)
    );
    module.set_operand(slots[0], new_value).unwrap();
    let unused = module
        .add_cast_constant(
            Type::Pointer { address_space: 0 },
            llparse::llvm_ir::Opcode::BitCast,
            old_value,
        )
        .unwrap();
    assert_eq!(
        module.erase_function_declaration(old),
        Err(IrError::LiveUses)
    );
    assert_eq!(module.remove_dead_constant_users(old_value), Ok(1));
    assert!(matches!(module.value(unused), Err(IrError::InvalidHandle)));
    module.erase_function_declaration(old).unwrap();
    assert_eq!(module.called_function(call), Ok(Some(new)));
    let cfg = module.control_flow_graph(caller).unwrap();
    assert_eq!(cfg.blocks().len(), 1);
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut module),
        Ok(0)
    );
    assert_eq!(module.instruction(call).unwrap().result, Some(result));
    assert_eq!(module.instruction(call).unwrap().operands(), slots);
    assert!(!stable(&module).contains("@old"));
}

#[test]
fn a_selected_declaration_set_can_drop_internal_prefix_cycles_and_preserve_inputs() {
    let mut module = Module::new();
    let a = module
        .add_function_signature("a", Type::Void, false, true)
        .unwrap();
    let b = module
        .add_function_signature("b", Type::Void, false, true)
        .unwrap();
    let av = module.function(a).unwrap().value;
    let bv = module.function(b).unwrap().value;
    let pa = module
        .add_function_data(
            a,
            FunctionDataKind::Prefix,
            Type::Pointer { address_space: 0 },
        )
        .unwrap();
    let pb = module
        .add_function_data(
            b,
            FunctionDataKind::Prefix,
            Type::Pointer { address_space: 0 },
        )
        .unwrap();
    module.set_operands(&[(pa, bv), (pb, av)]).unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let data = module
        .add_function_data(a, FunctionDataKind::Prologue, Type::Integer(32))
        .unwrap();
    module.set_operand(data, zero).unwrap();
    module.verify().unwrap();
    assert_eq!(module.erase_function_declaration(a), Err(IrError::LiveUses));
    assert_eq!(module.erase_function_declarations(&[a, b, a]), Ok(2));
    for slot in [pa, pb, data] {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
    }
    assert!(module.uses(zero).unwrap().is_empty());
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 0).unwrap(),
        zero
    );
    assert_eq!(module.functions().count(), 0);
    assert_eq!(stable(&module), "");
}

#[cfg(debug_assertions)]
#[test]
fn failures_and_empty_sets_preserve_declarations_operands_names_and_active_hints() {
    let mut module = llvm_parse::parse_module("declare void @free(i32 %a)\ndeclare void @used()\ndefine void @caller(i32 %x) {\nentry:\n %twice = add i32 %x, %x\n call void @used()\n ret void\n}\n").unwrap();
    let free = function(&module, "free");
    let used = function(&module, "used");
    let caller = function(&module, "caller");
    let x = module.function(caller).unwrap().arguments()[0];
    let hint = module
        .reserve_use_list_order(Some(caller), vec![1, 0])
        .unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    let text = stable(&module);
    let values: Vec<_> = module
        .values()
        .map(|(id, v)| (id, v.kind, v.ty, module.uses(id).unwrap().to_vec()))
        .collect();
    let operands: Vec<_> = module.operands().map(|(id, op)| (id, *op)).collect();
    let mut other = Module::new();
    let foreign = other
        .add_function_signature("foreign", Type::Void, false, true)
        .unwrap();
    for (selection, error) in [
        (vec![free, used], IrError::LiveUses),
        (vec![free, caller], IrError::InvalidDeclaration),
        (vec![free, foreign], IrError::ForeignHandle),
    ] {
        assert_eq!(module.erase_function_declarations(&selection), Err(error));
        assert_eq!(stable(&module), text);
        assert!(module.use_list_order_is_active(hint).unwrap());
        assert_eq!(
            module
                .values()
                .map(|(id, v)| (id, v.kind, v.ty, module.uses(id).unwrap().to_vec()))
                .collect::<Vec<_>>(),
            values
        );
        assert_eq!(
            module
                .operands()
                .map(|(id, op)| (id, *op))
                .collect::<Vec<_>>(),
            operands
        );
    }
    assert_eq!(module.erase_function_declarations(&[]), Ok(0));
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.erase_function_declarations(&[free, free]), Ok(1));
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module.erase_function_declaration(free),
        Err(IrError::InvalidHandle)
    );
    stable(&module);
    let staged_definition = module.add_function("no_blocks_yet");
    assert_eq!(
        module.erase_function_declaration(staged_definition),
        Err(IrError::InvalidDeclaration)
    );
}

#[test]
fn metadata_argument_users_and_context_scope_handles_require_explicit_repair() {
    let mut module =
        llvm_parse::parse_module("declare void @held(i32 %a)\n!0 = !{ptr @held}\n").unwrap();
    let held = function(&module, "held");
    let arg = module.function(held).unwrap().arguments()[0];
    let node = module.metadata_reference(0);
    let slot = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .next()
        .unwrap();
    assert_eq!(
        module.erase_function_declaration(held),
        Err(IrError::LiveUses)
    );
    let null = module
        .add_constant_value(
            Type::Pointer { address_space: 0 },
            llparse::llvm_ir::Constant::Null,
        )
        .unwrap();
    module.set_operand(slot, null).unwrap();
    let argument_user = module.add_value_as_metadata(arg).unwrap();
    assert_eq!(
        module.erase_function_declaration(held),
        Err(IrError::LiveUses)
    );
    module.erase_metadata_as_value(argument_user).unwrap();
    let scoped = module
        .add_metadata_as_value(Some(held), MetadataAsValueData::Null)
        .unwrap();
    module.verify().unwrap();
    assert_eq!(
        module.erase_function_declaration(held),
        Err(IrError::LiveUses)
    );
    module.erase_metadata_as_value(scoped).unwrap();
    module.erase_function_declaration(held).unwrap();
    assert_eq!(stable(&module), "!0 = !{ptr null}\n");
}

#[test]
fn scoped_pending_hints_are_discarded_when_their_declaration_is_retired() {
    let mut module = llvm_parse::parse_module("declare void @old()\n").unwrap();
    let old = function(&module, "old");
    let hint = module
        .reserve_use_list_order(Some(old), vec![1, 0])
        .unwrap();
    assert_eq!(
        module.use_list_order_is_active(hint),
        Err(IrError::InvalidUseListOrder)
    );
    module.erase_function_declaration(old).unwrap();
    assert_eq!(module.use_list_order_is_active(hint), Ok(false));
    assert_eq!(module.use_list_order(hint).unwrap().scope, None);
    assert_eq!(stable(&module), "");
}

#[test]
fn erased_staged_types_no_longer_block_binding_or_verification() {
    let mut module = Module::new();
    let missing = Type::Named("NoLongerNeeded".into());
    let old = module
        .add_function_signature("old", missing.clone(), false, true)
        .unwrap();
    module
        .add_argument(old, missing.clone(), Some("arg".into()))
        .unwrap();
    let unfilled = module
        .add_function_data(old, FunctionDataKind::Prefix, missing.clone())
        .unwrap();
    let unused = module
        .add_constant_value(missing, llparse::llvm_ir::Constant::Undef)
        .unwrap();
    assert_eq!(module.bind_type_names(), Err(IrError::InvalidType));
    module.erase_function_declaration(old).unwrap();
    assert!(matches!(
        module.operand(unfilled),
        Err(IrError::InvalidHandle)
    ));
    // A surviving staged value still requires its missing type definition.
    assert_eq!(module.bind_type_names(), Err(IrError::InvalidType));
    module.erase_constant(unused).unwrap();
    module.bind_type_names().unwrap();
    assert_eq!(stable(&module), "");
    let fresh = module
        .add_function_signature("old", Type::Void, false, true)
        .unwrap();
    assert_ne!(fresh, old);
    assert_eq!(stable(&module), "declare void @old()\n");
}
