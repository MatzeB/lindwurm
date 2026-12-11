use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}

fn returns(module: &Module, f: FunctionId) -> Vec<InstructionId> {
    module
        .function(f)
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .filter(|&id| module.instruction(id).unwrap().opcode == Opcode::Ret)
        .collect()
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

const TWO_RETURNS: &str = "define i32 @f(i1 %c, i64 %x) {\nentry:\n br i1 %c, label %left, label %right\nleft:\n ret i32 1, !annotation !0\nright:\n ret i32 2, !annotation !0\n}\n!0 = !{!\"return\"}\n";

#[test]
fn declaration_edits_preserve_identity_and_leave_callsite_repair_explicit() {
    let mut module = llvm_parse::parse_module("@address = global ptr @f\ndeclare i32 @f(i32)\ndefine i32 @caller(i32 %x) {\nentry:\n %r = call i32 @f(i32 %x)\n ret i32 %r\n}\nuselistorder ptr @f, { 1, 0 }\n").unwrap();
    let f = function(&module, "f");
    let value = module.function(f).unwrap().value;
    let args = module.function(f).unwrap().arguments().to_vec();
    let uses = module.value(value).unwrap().uses().to_vec();
    let items = module.items().to_vec();
    let caller = function(&module, "caller");
    let call = module
        .block(module.function(caller).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    assert_eq!(module.called_function(call), Ok(Some(f)));
    let before = format!("{module:?}");
    module
        .set_function_return_type(f, Type::Integer(32))
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert!(stable(&module).contains("uselistorder"));
    module
        .set_function_return_type(f, Type::Integer(64))
        .unwrap();
    assert_eq!(module.function(f).unwrap().value, value);
    assert_eq!(module.function(f).unwrap().arguments(), args);
    assert_eq!(module.value(value).unwrap().uses(), uses);
    assert_eq!(module.items(), items);
    assert_eq!(module.called_function(call), Ok(None));
    let text = stable(&module);
    assert!(text.contains("declare i64 @f(i32)"));
    assert!(text.contains("call i32 @f(i32 %x)"));
    assert!(!text.contains("uselistorder"));
}

#[test]
fn joint_edits_preserve_ret_identity_and_metadata_and_reuse_or_retire_slots() {
    let mut module = llvm_parse::parse_module(TWO_RETURNS).unwrap();
    let f = function(&module, "f");
    let rets = returns(&module, f);
    let slots: Vec<_> = rets
        .iter()
        .map(|&id| module.instruction(id).unwrap().operands()[0])
        .collect();
    let blocks = module.function(f).unwrap().blocks().to_vec();
    let metadata: Vec<_> = rets
        .iter()
        .map(|&id| module.instruction(id).unwrap().metadata().to_vec())
        .collect();
    let x = module.function(f).unwrap().arguments()[1];
    let seven = module.add_integer_constant(Type::Integer(64), 7).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_return_type(f, Type::Integer(64)),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{module:?}"), before);
    module
        .set_function_return_type_and_returns(
            f,
            Type::Integer(64),
            &[(rets[0], Some(x)), (rets[1], Some(seven))],
        )
        .unwrap();
    for (index, &id) in rets.iter().enumerate() {
        assert_eq!(module.instruction(id).unwrap().operands(), [slots[index]]);
        assert_eq!(module.instruction(id).unwrap().metadata(), metadata[index]);
    }
    assert_eq!(module.function(f).unwrap().blocks(), blocks);
    stable(&module);
    module
        .set_function_return_type_and_returns(f, Type::Void, &[(rets[0], None), (rets[1], None)])
        .unwrap();
    for &id in &rets {
        assert!(module.instruction(id).unwrap().operands().is_empty());
    }
    for &slot in &slots {
        assert!(module.operand(slot).is_err());
    }
    assert!(module.value(x).unwrap().uses().is_empty());
    assert!(module.value(seven).unwrap().uses().is_empty());
    stable(&module);
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    module
        .set_function_return_type_and_returns(
            f,
            Type::Integer(32),
            &[(rets[0], Some(one)), (rets[1], Some(one))],
        )
        .unwrap();
    for (index, &id) in rets.iter().enumerate() {
        assert_ne!(module.instruction(id).unwrap().operands()[0], slots[index]);
        assert_eq!(module.instruction(id).unwrap().metadata(), metadata[index]);
    }
    stable(&module);
}

#[test]
fn conflicts_and_late_wrong_scope_edits_preserve_the_entire_graph() {
    let mut module = llvm_parse::parse_module(
        &(TWO_RETURNS.to_owned()
            + "define i64 @other(i64 %foreign) {\nentry:\n ret i64 %foreign\n}\n"),
    )
    .unwrap();
    let f = function(&module, "f");
    let rets = returns(&module, f);
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let foreign = module
        .function(function(&module, "other"))
        .unwrap()
        .arguments()[0];
    let before = format!("{module:?}");
    for (edits, error) in [
        (
            vec![(rets[0], Some(one)), (rets[0], None)],
            IrError::ConflictingReturnAssignment,
        ),
        (
            vec![(rets[0], Some(one)), (rets[1], Some(foreign))],
            IrError::CrossFunction,
        ),
        (vec![(rets[0], Some(one))], IrError::TypeMismatch),
    ] {
        assert_eq!(
            module.set_function_return_type_and_returns(f, Type::Integer(64), &edits),
            Err(error)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let old = module
        .operand(module.instruction(rets[0]).unwrap().operands()[0])
        .unwrap()
        .value
        .unwrap();
    module
        .set_function_return_type_and_returns(
            f,
            Type::Integer(32),
            &[(rets[0], Some(old)), (rets[0], Some(old))],
        )
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn signature_attributes_and_live_ifunc_resolvers_reject_incompatible_return_types() {
    for source in [
        "declare nonnull ptr @f()\n",
        "declare i32 @f(i32 returned)\n",
        "declare void @f(ptr sret(i32))\n",
    ] {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let f = function(&module, "f");
        let before = format!("{module:?}");
        assert_eq!(
            module.set_function_return_type(f, Type::Integer(64)),
            Err(IrError::InvalidAttribute)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    let mut module = llvm_parse::parse_module("@alias = alias ptr (), ptr @resolver\n@dynamic = ifunc void (), ptr @alias\ndefine ptr @resolver() {\nentry:\n ret ptr null\n}\n").unwrap();
    let f = function(&module, "resolver");
    let ret = returns(&module, f)[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_return_type_and_returns(f, Type::Void, &[(ret, None)]),
        Err(IrError::InvalidIndirectSymbol)
    );
    assert_eq!(format!("{module:?}"), before);
    let ptr = Type::Pointer { address_space: 1 };
    let null = module
        .add_constant_value(ptr.clone(), Constant::Null)
        .unwrap();
    module
        .set_function_return_type_and_returns(f, ptr, &[(ret, Some(null))])
        .unwrap();
    stable(&module);
}

#[test]
fn native_staged_return_slots_can_be_refined_and_no_return_bodies_need_no_rewrite() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let block = module.append_block(f, None).unwrap();
    let ret = module
        .append_instruction(block, Opcode::Ret, None, 1)
        .unwrap();
    let slot = module.instruction(ret).unwrap().operands()[0];
    module
        .set_function_return_type(f, Type::Integer(64))
        .unwrap();
    assert_eq!(module.instruction(ret).unwrap().operands(), [slot]);
    assert_eq!(module.operand(slot).unwrap().value, None);
    let value = module.add_integer_constant(Type::Integer(64), 123).unwrap();
    module.set_operand(slot, value).unwrap();
    stable(&module);
    let mut module =
        llvm_parse::parse_module("define void @f() noreturn {\nentry:\n unreachable\n}\n").unwrap();
    let f = function(&module, "f");
    module
        .set_function_return_type(f, Type::Integer(64))
        .unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn invalid_handles_roles_types_and_assembly_inputs_fail_before_any_mutation() {
    let mut module = llvm_parse::parse_module(TWO_RETURNS).unwrap();
    let f = function(&module, "f");
    let rets = returns(&module, f);
    let branch = module
        .block(module.function(f).unwrap().blocks()[0])
        .unwrap()
        .instructions()[0];
    let asm = module
        .add_inline_asm(
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            0,
            InlineAsmProperties::default(),
        )
        .unwrap();
    let asm_value = module.inline_asm(asm).unwrap().value;
    let mut other = Module::new();
    let foreign_function = other.add_function("foreign");
    let foreign_value = other.add_integer_constant(Type::Integer(64), 1).unwrap();
    let foreign_type = other.declare_struct("foreign").unwrap();
    let foreign_type = other.named_type_ref(foreign_type).unwrap();
    // Interning a type is no mutation of the IR; intern before the snapshot.
    module.intern(other.ty(foreign_type).clone());
    module.intern(Type::Integer(0));
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_return_type(foreign_function, Type::Void),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_return_type(f, other.ty(foreign_type).clone()),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_return_type(f, Type::Integer(0)),
        Err(IrError::InvalidType)
    );
    assert_eq!(
        module.set_function_return_type_and_returns(f, Type::Void, &[(branch, None)]),
        Err(IrError::InvalidInstructionRewrite)
    );
    assert_eq!(
        module.set_function_return_type_and_returns(
            f,
            Type::Integer(64),
            &[(rets[0], Some(foreign_value))]
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_function_return_type_and_returns(
            f,
            Type::Pointer { address_space: 0 },
            &[(rets[0], Some(asm_value)), (rets[1], Some(asm_value))]
        ),
        Err(IrError::InvalidInlineAsmUse)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);

    let stale = module.add_function("stale");
    let block = module.append_block(stale, None).unwrap();
    let ret = module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    module.delete_function_body(stale).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.set_function_return_type_and_returns(f, Type::Void, &[(ret, None)]),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    module.erase_function_declaration(stale).unwrap();
    assert_eq!(
        module.set_function_return_type(stale, Type::Void),
        Err(IrError::InvalidHandle)
    );
}

#[test]
fn rejected_joint_edits_and_exact_noops_preserve_active_use_order_hints() {
    let mut module = llvm_parse::parse_module("@address = global ptr @f\ndefine i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, %x\n ret i32 %sum\n uselistorder i32 %x, { 1, 0 }\n}\ndefine i32 @caller(i32 %x) {\nentry:\n %r = call i32 @f(i32 %x)\n ret i32 %r\n}\nuselistorder ptr @f, { 1, 0 }\n").unwrap();
    let f = function(&module, "f");
    let ret = returns(&module, f)[0];
    let slot = module.instruction(ret).unwrap().operands()[0];
    let value = module.operand(slot).unwrap().value.unwrap();
    let before = format!("{module:?}");
    let text = stable(&module);
    assert!(text.contains("uselistorder"));
    module
        .set_function_return_type_and_returns(
            f,
            Type::Integer(32),
            &[(ret, Some(value)), (ret, Some(value))],
        )
        .unwrap();
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        module.set_function_return_type_and_returns(f, Type::Void, &[]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(stable(&module), text);
    module
        .set_function_return_type_and_returns(f, Type::Void, &[(ret, None)])
        .unwrap();
    assert!(!stable(&module).contains("uselistorder"));
}

#[test]
fn native_return_reduction_composes_with_dce_and_unused_parameter_removal() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let value = module.function(f).unwrap().value;
    let x = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let block = module.append_block(f, Some("entry".into())).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let add = module
        .append_instruction_with_operands(
            block,
            Opcode::Add,
            Some((TypeRef::I32, Some("sum".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[x, one],
        )
        .unwrap();
    let sum = module.instruction(add).unwrap().result.unwrap();
    let ret = module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[sum])
        .unwrap();
    stable(&module);
    module
        .set_function_return_type_and_returns(f, Type::Void, &[(ret, None)])
        .unwrap();
    assert!(module.value(sum).unwrap().uses().is_empty());
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code(&mut module, f),
        Ok(1)
    );
    assert!(module.instruction(add).is_err());
    assert!(module.value(x).unwrap().uses().is_empty());
    assert_eq!(
        module.set_function_parameters(f, &[], false),
        Ok(vec![None])
    );
    assert!(module.value(x).is_err());
    assert_eq!(module.function(f).unwrap().value, value);
    assert_eq!(module.block(block).unwrap().instructions(), [ret]);
    assert!(stable(&module).contains("define void @f()"));
}
