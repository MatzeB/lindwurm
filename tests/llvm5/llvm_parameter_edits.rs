// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::{
    Attribute, AttributeKind, FunctionId, IrError, MetadataAttachment, Module, Type, ValueKind,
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
fn unused_parameter_elimination_and_call_repair_keep_function_body_and_result_handles() {
    let mut module = llvm_parse::parse_module("define internal i32 @target(i32 %dead, i32 %keep) {\nentry:\n %r = add i32 %keep, 1\n ret i32 %r\n}\ndefine i32 @caller(i32 %x) {\nentry:\n %r = call i32 @target(i32 9, i32 %x)\n ret i32 %r\n}\n").unwrap();
    let target = function(&module, "target");
    let target_value = module.function(target).unwrap().value;
    let args = module.function(target).unwrap().arguments().to_vec();
    let body = module.function(target).unwrap().blocks().to_vec();
    let add = module.block(body[0]).unwrap().instructions()[0];
    let slot = module.instruction(add).unwrap().operands()[0];
    let caller = function(&module, "caller");
    let call = module
        .block(module.function(caller).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let result = module.instruction(call).unwrap().result;
    let x = module.function(caller).unwrap().arguments()[0];
    let mut properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    assert_eq!(
        module
            .set_function_parameters(target, &args[1..], false)
            .unwrap(),
        [None, Some(0)]
    );
    assert_eq!(module.value(args[0]).unwrap_err(), IrError::InvalidHandle);
    assert_eq!(module.name(args[0]), Err(IrError::InvalidHandle));
    assert_eq!(
        module.value(args[1]).unwrap().kind,
        ValueKind::Argument {
            function: target,
            index: 0
        }
    );
    assert_eq!(module.operand(slot).unwrap().value, Some(args[1]));
    assert_eq!(module.function(target).unwrap().value, target_value);
    assert_eq!(module.function(target).unwrap().blocks(), body);
    assert_eq!(module.called_function(call).unwrap(), None); // caller still has its own old prototype
    properties.argument_types.remove(0);
    properties.argument_attributes.remove(0);
    module
        .set_call_properties_and_operands(call, properties, &[target_value, x])
        .unwrap();
    assert_eq!(module.called_function(call).unwrap(), Some(target));
    assert_eq!(module.instruction(call).unwrap().result, result);
    assert!(stable(&module).contains("define internal i32 @target(i32 %keep)"));
    let new = module
        .add_argument(target, Type::Integer(8), Some("fresh".into()))
        .unwrap();
    assert_ne!(new, args[0]);
    assert!(module.value(args[0]).is_err());
}

#[test]
fn reordering_live_parameters_moves_attributes_without_rewriting_their_users() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 signext returned %a, i64 zeroext %b) {\nentry:\n %probe = add i32 %a, 0, !custom !{i64 0}\n ret i32 %a\n}\n").unwrap();
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    module.add_value_as_metadata(args[1]).unwrap();

    let attributes: Vec<_> = (0..2)
        .map(|i| {
            module
                .function(f)
                .unwrap()
                .argument_attributes(i)
                .unwrap()
                .to_vec()
        })
        .collect();
    let uses: Vec<_> = args
        .iter()
        .map(|&a| module.uses(a).unwrap().to_vec())
        .collect();
    assert_eq!(
        module
            .set_function_parameters(f, &[args[1], args[0]], false)
            .unwrap(),
        [Some(1), Some(0)]
    );
    for (new, &old) in [1, 0].iter().enumerate() {
        assert_eq!(
            module.value(args[old]).unwrap().kind,
            ValueKind::Argument {
                function: f,
                index: new as u32
            }
        );
        assert_eq!(
            module
                .function(f)
                .unwrap()
                .argument_attributes(new)
                .unwrap(),
            attributes[old]
        );
        assert_eq!(module.uses(args[old]).unwrap(), uses[old]);
    }
    assert!(stable(&module).contains("@f(i64 zeroext %b, i32 signext returned %a)"));
}

#[test]
fn allocsize_indices_follow_identity_and_shared_groups_are_cloned_only_when_changed() {
    let mut module = llvm_parse::parse_module("declare ptr @alloc(i64 %unused, i64 %size, i64 %count) allocsize(1, 2) #0\ndeclare ptr @other(i64, i64, i64) #0\nattributes #0 = { nounwind allocsize(1, 2) \"tag\"=\"original\" }\n").unwrap();
    let f = function(&module, "alloc");
    let other = function(&module, "other");
    let args = module.function(f).unwrap().arguments().to_vec();
    let group = module.function(f).unwrap().attribute_groups()[0];
    let group_attributes = module.attribute_group(group).unwrap().attributes.clone();
    // Repeated references to one original group must reuse one per-function copy.
    module.add_function_attribute_group(f, group).unwrap();
    assert_eq!(
        module
            .set_function_parameters(f, &[args[2], args[1]], false)
            .unwrap(),
        [None, Some(1), Some(0)]
    );
    let expected = Attribute::AllocationSize {
        element_size_argument: 1,
        number_of_elements_argument: Some(0),
    };
    assert!(module.function(f).unwrap().attributes().contains(&expected));
    let cloned = module.function(f).unwrap().attribute_groups().to_vec();
    assert_eq!(cloned.len(), 2);
    assert_eq!(cloned[0], cloned[1]);
    assert_ne!(cloned[0], group);
    assert!(
        module
            .attribute_group(cloned[0])
            .unwrap()
            .attributes
            .as_ref()
            .unwrap()
            .contains(&expected)
    );
    assert_eq!(module.function(other).unwrap().attribute_groups(), [group]);
    assert_eq!(
        module.attribute_group(group).unwrap().attributes,
        group_attributes
    );
    stable(&module);
    assert_eq!(
        module
            .set_function_parameters(f, &[args[1]], false)
            .unwrap(),
        [None, Some(0)]
    );
    assert!(
        !module
            .function_attributes(f)
            .unwrap()
            .iter()
            .any(|a| a.kind() == Some(AttributeKind::AllocSize))
    );
    assert!(
        module
            .function_attributes(f)
            .unwrap()
            .iter()
            .any(|a| a.kind() == Some(AttributeKind::NoUnwind))
    );
    assert_eq!(
        module.attribute_group(group).unwrap().attributes,
        group_attributes
    );
    stable(&module);
    let mut unchanged = llvm_parse::parse_module(
        "declare ptr @f(i64 %size, i32 %unused) #0\nattributes #0 = { allocsize(0) }\n",
    )
    .unwrap();
    let f = function(&unchanged, "f");
    let args = unchanged.function(f).unwrap().arguments().to_vec();
    let group = unchanged.function(f).unwrap().attribute_groups()[0];
    unchanged
        .set_function_parameters(f, &args[..1], false)
        .unwrap();
    assert_eq!(unchanged.function(f).unwrap().attribute_groups(), [group]);
    stable(&unchanged);
}

#[test]
fn ordinary_metadata_and_debug_uses_prevent_parameter_erasure_until_replaced() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %a, i32 %b) {\nentry:\n %r = add i32 %a, %a, !custom !{i32 0}\n ret i32 %r\n}\n").unwrap();
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    module.add_value_as_metadata(args[1]).unwrap();

    let before = stable(&module);
    assert_eq!(
        module.set_function_parameters(f, &args[..1], false),
        Err(IrError::LiveUses)
    );
    assert_eq!(
        module.set_function_parameters(f, &args[1..], false),
        Err(IrError::LiveUses)
    );
    assert_eq!(stable(&module), before);
    let mut debug =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = function(&debug, "records");
    let args = debug.function(f).unwrap().arguments().to_vec();
    assert_eq!(
        debug.set_function_parameters(f, &args[..1], false),
        Err(IrError::LiveUses)
    );
    let null = debug
        .add_constant_value(
            Type::Pointer { address_space: 0 },
            llparse::llvm_ir::Constant::Null,
        )
        .unwrap();
    debug.replace_all_uses(args[1], null).unwrap();
    debug.set_function_parameters(f, &args[..1], false).unwrap();
    assert_eq!(debug.value(args[1]).unwrap_err(), IrError::InvalidHandle);
    stable(&debug);
}

#[test]
fn noops_preserve_hints_and_variadic_changes_and_empty_signatures_are_supported() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %a, i8 %unused) {\nentry:\n %r = add i32 %a, %a\n ret i32 %r\n uselistorder i32 %a, {1, 0}\n}\ndeclare void @empty(i32)\n").unwrap();
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    let hint = module.function(f).unwrap().use_list_orders()[0];
    let before = stable(&module);
    assert_eq!(
        module.set_function_parameters(f, &args, false).unwrap(),
        [Some(0), Some(1)]
    );
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(stable(&module), before);
    module.set_function_parameters(f, &args, true).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert!(module.function(f).unwrap().variadic);
    stable(&module);
    let empty = function(&module, "empty");
    assert_eq!(
        module.set_function_parameters(empty, &[], true).unwrap(),
        [None]
    );
    assert!(module.function(empty).unwrap().arguments().is_empty());
    assert!(module.function(empty).unwrap().variadic);
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn malformed_foreign_and_cross_function_lists_leave_signatures_unchanged() {
    let mut module =
        llvm_parse::parse_module("declare void @f(i32)\ndeclare void @g(i32)\n").unwrap();
    let foreign = llvm_parse::parse_module("declare void @f(i32)\n").unwrap();
    let f = function(&module, "f");
    let a = module.function(f).unwrap().arguments()[0];
    let b = module.function(function(&module, "g")).unwrap().arguments()[0];
    let constant = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let other = foreign.functions().next().unwrap().1.arguments()[0];
    let before = stable(&module);
    assert_eq!(
        module.set_function_parameters(f, &[a, a], false),
        Err(IrError::InvalidArgumentList)
    );
    assert_eq!(
        module.set_function_parameters(f, &[constant], false),
        Err(IrError::InvalidArgumentList)
    );
    assert_eq!(
        module.set_function_parameters(f, &[b], false),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.set_function_parameters(f, &[other], false),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_parameters(foreign.functions().next().unwrap().0, &[], false),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(stable(&module), before);
}

#[cfg(debug_assertions)]
#[test]
fn function_metadata_lists_allow_repeated_type_kinds_and_check_scope_atomically() {
    let mut module = llvm_parse::parse_module_unverified("define i32 @f(i32 %x) !type !0 !type !1 {\nentry:\n %r = add i32 %x, %x\n ret i32 %r\n uselistorder i32 %x, {1, 0}\n}\ndefine i32 @g(i32 %y) {\nentry:\n %r = add i32 %y, 1, !custom !{i32 %y}\n ret i32 %r\n}\n!0 = !{i64 0, !\"type.a\"}\n!1 = !{i64 0, !\"type.b\"}\n").unwrap();
    let f = function(&module, "f");
    let attachments = module.function(f).unwrap().metadata().to_vec();
    let hint = module.function(f).unwrap().use_list_orders()[0];
    module.verify_links().unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    let md_foreign = module.metadata_kinds.register("foreign");
    let md_local = module.metadata_kinds.register("local");
    let before = format!("{module:?}");
    module
        .set_function_metadata(f, attachments.clone())
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    let g = module.function(function(&module, "g")).unwrap();
    let other_scope = module
        .instruction(module.block(g.blocks()[0]).unwrap().instructions()[0])
        .unwrap()
        .metadata()[0]
        .node;
    assert_eq!(
        module.set_function_metadata(
            f,
            vec![MetadataAttachment {
                kind: md_local,
                node: other_scope
            }]
        ),
        Err(IrError::CrossFunction)
    );
    assert_eq!(
        module.set_function_metadata(
            f,
            vec![MetadataAttachment {
                kind: u32::MAX,
                node: attachments[0].node
            }]
        ),
        Err(IrError::InvalidMetadata)
    );
    let mut other = Module::new();
    let foreign = other.metadata_reference(0);
    assert_eq!(
        module.set_function_metadata(
            f,
            vec![MetadataAttachment {
                kind: md_foreign,
                node: foreign
            }]
        ),
        Err(IrError::ForeignHandle)
    );
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(format!("{module:?}"), before);
    let reordered = vec![
        attachments[1].clone(),
        attachments[0].clone(),
        attachments[1].clone(),
    ];
    module.set_function_metadata(f, reordered.clone()).unwrap();
    assert_eq!(module.function(f).unwrap().metadata(), reordered);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    module.set_function_metadata(f, vec![]).unwrap();
    assert!(module.function(f).unwrap().metadata().is_empty());
    // Repair the provisional local tuple before completing/printing the module.
    let slot = module
        .owner_operands(llparse::llvm_ir::OperandOwner::Metadata(other_scope))
        .unwrap()
        .next()
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    module.set_operand(slot, zero).unwrap();
    stable(&module);
}

#[test]
fn unnamed_parameter_erasure_renumbers_printed_slots_without_changing_users() {
    let mut module =
        llvm_parse::parse_module("define i64 @f(i8, i64) {\n ret i64 %1\n}\n").unwrap();
    let f = function(&module, "f");
    let args = module.function(f).unwrap().arguments().to_vec();
    let ret = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let slot = module.instruction(ret).unwrap().operands()[0];
    module
        .set_function_parameters(f, &args[1..], false)
        .unwrap();
    assert_eq!(module.operand(slot).unwrap().value, Some(args[1]));
    assert_eq!(module.name(args[1]).unwrap(), None);
    assert!(stable(&module).contains("ret i64 %0"));
}
