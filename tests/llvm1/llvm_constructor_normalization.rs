use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Attribute, AttributeKind, Constant, InstructionId, IrError, Module, Opcode, Type, UseListTarget,
};
use llparse::{llvm_parse, llvm_print};

fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .filter(|&id| module.instruction(id).unwrap().opcode.is_call_like())
        .collect()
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
fn parsed_immarg_expressions_materialize_scalar_literals_before_verification() {
    let source = "declare void @llvm.test.i32(i32 immarg)\ndeclare void @llvm.test.i1(i1 immarg)\ndeclare void @llvm.test.f32(float immarg)\ndefine void @f() {\nentry:\n call void @llvm.test.i32(i32 add (i32 2, i32 3))\n call void @llvm.test.i32(i32 ptrtoint (ptr null to i32))\n call void @llvm.test.i1(i1 xor (i1 true, i1 false))\n call void @llvm.test.f32(float bitcast (i32 1065353216 to float))\n ret void\n}\n";
    for parse in [
        llvm_parse::parse_module,
        llvm_parse::parse_module_unverified,
    ] {
        let module = parse(source).unwrap();
        let ids = calls(&module);
        let constants: Vec<_> = ids
            .iter()
            .map(|&id| {
                let slot = module
                    .instruction(id)
                    .unwrap()
                    .call_operands()
                    .unwrap()
                    .arguments[0];
                module
                    .value(module.operand(slot).unwrap().value.unwrap())
                    .unwrap()
                    .constant
                    .clone()
                    .unwrap()
            })
            .collect();
        assert!(matches!(&constants[0], Constant::Integer(v) if v.to_string() == "5"));
        assert!(matches!(&constants[1], Constant::Integer(v) if v.to_string() == "0"));
        assert_eq!(constants[2], Constant::Bool(true));
        assert_eq!(constants[3], Constant::Floating(0x3f800000));
        stable(&module);
    }
}

#[test]
fn native_materialization_only_changes_declared_immediates_and_keeps_context_constants() {
    let mut module = llvm_parse::parse_module("declare void @llvm.test(i32 immarg, i32, i32 immarg)\ndefine void @f(i32 %x) {\nentry:\n %unused = add i32 %x, %x\n call void @llvm.test(i32 0, i32 0, i32 0) [\"deopt\"(i32 0)]\n ret void\n}\n").unwrap();
    let call = calls(&module)[0];
    let f = module.instruction(call).unwrap().parent;
    let f = module.block(f).unwrap().parent;
    let x = module.function(f).unwrap().arguments()[0];
    let ty = TypeRef::I32;
    let two = module.add_integer_constant(ty, 2).unwrap();
    let three = module.add_integer_constant(ty, 3).unwrap();
    let sum = module
        .add_binary_constant(ty, Opcode::Add, Default::default(), [two, three])
        .unwrap();
    let original = module.instruction(call).unwrap();
    let slots = original.operands().to_vec();
    let args = original.call_operands().unwrap().arguments.to_vec();
    let bundle = original.bundle_inputs(0).unwrap()[0];
    let sum_slots = match module.value(sum).unwrap().constant.as_ref().unwrap() {
        Constant::Binary { operands, .. } => *operands,
        _ => panic!(),
    };
    module
        .set_operands(&[
            (args[0], sum),
            (args[1], sum),
            (args[2], sum),
            (bundle, sum),
        ])
        .unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidCall));
    let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    assert_eq!(module.materialize_call_immediates(call).unwrap(), 2);
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.instruction(call).unwrap().operands(), slots);
    let literal = module.operand(args[0]).unwrap().value.unwrap();
    assert_eq!(module.operand(args[2]).unwrap().value, Some(literal));
    assert!(
        matches!(module.value(literal).unwrap().constant.as_ref(), Some(Constant::Integer(v)) if v.to_string() == "5")
    );
    assert_eq!(module.operand(args[1]).unwrap().value, Some(sum));
    assert_eq!(module.operand(bundle).unwrap().value, Some(sum));
    assert!(
        matches!(module.value(sum).unwrap().constant.as_ref(), Some(Constant::Binary { operands, .. }) if *operands == sum_slots)
    );
    let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    module.verify().unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let parsed = llvm_parse::parse_module(&before).unwrap();
    let canonical = stable(&parsed);
    assert!(!canonical.contains("add (i32 2, i32 3)"));
    assert_eq!(module.materialize_call_immediates(call).unwrap(), 0);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[test]
fn integer_to_float_bitcasts_preserve_raw_bits_across_scalar_formats() {
    for (ty, width, raw) in [
        (Type::Half, 16, 0x3c00_u128),
        (Type::BFloat, 16, 0x3f80),
        (Type::Float, 32, 0x80000000),
        (Type::Double, 64, 0x7ff8000000000042),
        (Type::X86Fp80, 80, 1 << 79),
        (Type::Fp128, 128, 1 << 127),
        (Type::PpcFp128, 128, 0),
    ] {
        let ty = llparse::llvm_ir::OwnedType::new(ty);
        let source = format!(
            "declare void @llvm.test({ty} immarg)\ndefine void @f() {{\nentry:\n call void @llvm.test({ty} zeroinitializer)\n ret void\n}}\n"
        );
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let call = calls(&module)[0];
        let input = module
            .add_integer_constant(Type::Integer(width), raw)
            .unwrap();
        let cast = module
            .add_cast_constant(ty, Opcode::BitCast, input)
            .unwrap();
        let slot = module
            .instruction(call)
            .unwrap()
            .call_operands()
            .unwrap()
            .arguments[0];
        module.set_operand(slot, cast).unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidCall));
        assert_eq!(module.materialize_call_immediates(call).unwrap(), 1);
        let literal = module.operand(slot).unwrap().value.unwrap();
        assert_eq!(
            module.value(literal).unwrap().constant,
            Some(Constant::Floating(raw))
        );
        assert!(module.value(cast).is_ok());
        stable(&module);
    }
}

#[test]
fn unsupported_and_non_immediate_inputs_remain_invalid_and_explicit_flags_do_not_bypass_declarations()
 {
    for (ty, value) in [
        ("i32", "%x"),
        ("i32", "undef"),
        ("i32", "poison"),
        ("i64", "ptrtoint (ptr @symbol to i64)"),
        ("<2 x i32>", "zeroinitializer"),
        ("ppc_fp128", "bitcast (i128 1 to ppc_fp128)"),
    ] {
        let input = format!(
            "@symbol = external global i8\ndeclare void @llvm.test({ty} immarg)\ndefine void @f({ty} %x) {{\nentry:\n call void @llvm.test({ty} {value})\n ret void\n}}\n"
        );
        let mut module = llvm_parse::parse_module_unverified(&input).unwrap();
        assert_eq!(
            module
                .materialize_call_immediates(calls(&module)[0])
                .unwrap(),
            0
        );
        assert_eq!(module.verify(), Err(IrError::InvalidCall));
    }
    let bad_flag = "declare void @llvm.test(i32)\ndefine void @f() {\nentry:\n call void @llvm.test(i32 immarg add (i32 2, i32 3))\n ret void\n}\n";
    let module = llvm_parse::parse_module_unverified(bad_flag).unwrap();
    assert_eq!(module.verify(), Err(IrError::InvalidAttribute));
}

#[test]
fn missing_source_attribute_groups_are_resolved_empty_and_can_be_defined_later() {
    let source = "@data = global i32 0 #9\ndeclare void @callee() #9\ndefine void @f() #9 {\nentry:\n call void @callee() #9\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let f = module.functions().find(|(_, f)| f.declaration).unwrap().0;
    let group = module.function(f).unwrap().attribute_groups()[0];
    assert!(
        module
            .attribute_group(group)
            .unwrap()
            .attributes
            .as_ref()
            .unwrap()
            .is_empty()
    );
    assert!(module.function_attributes(f).unwrap().is_empty());
    assert!(
        module
            .call_attributes(calls(&module)[0])
            .unwrap()
            .is_empty()
    );
    assert!(
        module
            .global_attributes(module.globals().next().unwrap().0)
            .unwrap()
            .is_empty()
    );
    let printed = stable(&module);
    assert!(!printed.contains("#9"));
    let attribute = Attribute::String {
        name: b"late".to_vec(),
        value: Some(b"defined".to_vec()),
    };
    assert_eq!(
        module
            .define_attribute_group(9, vec![attribute.clone()])
            .unwrap(),
        group
    );
    assert!(module.function_attributes(f).unwrap().contains(&&attribute));
    let printed = stable(&module);
    assert!(printed.contains("attributes #9 = { \"late\"=\"defined\" }"));
    assert!(printed.contains("@callee() #9"));
}

#[test]
fn forward_real_groups_remain_visible_and_native_pending_groups_stay_unresolved() {
    let mut module =
        llvm_parse::parse_module("declare void @g() #99 #4\nattributes #4 = { nounwind }\n")
            .unwrap();
    let f = module.functions().next().unwrap().0;
    assert!(
        module
            .function_attributes(f)
            .unwrap()
            .contains(&&Attribute::Flag(AttributeKind::NoUnwind))
    );
    let text = stable(&module);
    assert!(!text.contains("#99"));
    assert!(text.contains("#4"));
    assert!(llvm_parse::parse_module("attributes #4 = {}\n").is_err());
    let pending = module.attribute_group_reference(123);
    module.add_function_attribute_group(f, pending).unwrap();
    assert!(
        module
            .attribute_group(pending)
            .unwrap()
            .attributes
            .is_none()
    );
    assert_eq!(
        module.function_attributes(f),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(module.verify(), Err(IrError::InvalidAttribute));
}

#[test]
fn missing_call_groups_on_invoke_callbr_and_call_print_without_dangling_references() {
    let source = "declare void @g()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n invoke void @g() #8 to label %normal unwind label %unwind\nnormal:\n callbr void asm sideeffect \"\", \"!i\"() #9 to label %exit [label %alternate]\nalternate:\n ret void\nexit:\n call void @g() #10\n ret void\nunwind:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    assert_eq!(calls(&module).len(), 3);
    for call in calls(&module) {
        assert!(module.call_attributes(call).unwrap().is_empty());
    }
    let printed = stable(&module);
    assert!(!printed.contains('#'));
}

#[test]
fn parser_constructor_folds_do_not_leave_phantom_uses_in_use_list_orders() {
    let source = "declare void @llvm.test(i32 immarg)\ndefine i32 @f() {\nentry:\n call void @llvm.test(i32 add (i32 2, i32 3))\n %v = add i32 2, 2\n ret i32 %v\n}\nuselistorder i32 2, {1, 0}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    assert_eq!(module.ordinary_uses(two).unwrap().len(), 2);
    assert!(stable(&module).contains("uselistorder i32 2, { 1, 0 }"));

    // The directive's target is constructed using the same folding rules as
    // operands, so it refers to the shared literal used by both instructions.
    let source = "define i32 @f() {\nentry:\n %a = add i32 add (i32 2, i32 3), 5\n ret i32 %a\n}\nuselistorder i32 add (i32 2, i32 3), {1, 0}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let text = stable(&module);
    assert!(text.contains("%a = add i32 5, 5"));
    assert!(text.contains("uselistorder i32 5, { 1, 0 }"));
}

#[test]
fn scalar_constructor_folding_applies_to_globals_nested_expressions_and_metadata() {
    let source = "@folded = global i32 mul (i32 add (i32 2, i32 3), i32 4)\n@unknown = global i32 add (i32 poison, i32 1)\n@undef = global float bitcast (i32 undef to float)\n@bits = global float bitcast (i32 -2147483648 to float)\n!named = !{!0}\n!0 = !{i32 add (i32 2, i32 3)}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let text = stable(&module);
    assert!(text.contains("@folded = global i32 20"));
    assert!(text.contains("@unknown = global i32 poison"));
    assert!(text.contains("@undef = global float undef"));
    assert!(text.contains("!0 = !{i32 5}"));
    assert!(!text.contains("bitcast"));
    for (_, global) in module.globals() {
        let initializer = module
            .operand(global.initializer.unwrap())
            .unwrap()
            .value
            .unwrap();
        assert!(!matches!(
            module.value(initializer).unwrap().constant,
            Some(Constant::Binary { .. } | Constant::Cast { .. })
        ));
    }
}

#[test]
fn native_scalar_materialization_preserves_handles_users_and_hints() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i32 %x) {\nentry:\n %a = add i32 %x, %x\n ret i32 %a\n}\n",
    )
    .unwrap();
    let (f, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let sum = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            Default::default(),
            [two, three],
        )
        .unwrap();
    let hint = module.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    let before_uses = module.value(two).unwrap().uses().to_vec();
    let result = module.materialize_scalar_constant(sum).unwrap();
    assert_ne!(result, sum);
    assert_eq!(module.materialize_scalar_constant(sum).unwrap(), result);
    assert!(matches!(
        module.value(sum).unwrap().constant,
        Some(Constant::Binary { .. })
    ));
    assert_eq!(module.value(two).unwrap().uses(), before_uses);
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(
        module.materialize_scalar_constant(x),
        Err(IrError::InvalidConstant)
    );
    module.verify().unwrap();
}

#[test]
fn resolving_later_expression_targets_keeps_earlier_source_directives_checked() {
    let source = "define i32 @f() {\nentry:\n %a = add i32 2, 2\n %b = add i32 5, 5\n ret i32 %a\n}\nuselistorder i32 2, {1, 0}\nuselistorder i32 add (i32 2, i32 3), {1, 0}\n";
    let module = llvm_parse::parse_module(source).unwrap();
    let text = stable(&module);
    assert_eq!(text.matches("uselistorder i32").count(), 2);
    let invalid = source.replacen("i32 2, {1, 0}", "i32 2, {2, 1, 0}", 1);
    assert!(llvm_parse::parse_module(&invalid).is_err());
}
