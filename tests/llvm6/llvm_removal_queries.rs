// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print, llvm_transform};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}

fn instructions(module: &Module, name: &str) -> Vec<InstructionId> {
    module
        .function(function(module, name))
        .unwrap()
        .blocks()
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .collect()
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn dce_uses_declared_call_contracts_and_removes_newly_dead_inputs() {
    let mut module = llvm_parse::parse_module("declare i32 @pure(i32) nounwind willreturn memory(none)\ndefine i32 @f(i32 %x) {\nentry:\n %input = add i32 %x, 1\n %dead = call i32 @pure(i32 %input)\n ret i32 %x\n}\n").unwrap();
    let f = function(&module, "f");
    let ids = instructions(&module, "f");
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(2));
    assert!(module.instruction(ids[0]).is_err());
    assert!(module.instruction(ids[1]).is_err());
    stable(&module);
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(0));
}

#[test]
fn call_contract_matrix_distinguishes_writes_unwinding_and_nontermination() {
    for (attributes, side_effects, removable) in [
        ("nounwind willreturn memory(none)", false, true),
        ("nounwind willreturn memory(read)", false, true),
        ("nounwind willreturn memory(write)", true, false),
        ("nounwind willreturn", true, false),
        ("willreturn memory(none)", true, false),
        ("nounwind memory(none)", true, false),
        ("nounwind noreturn memory(none)", true, false),
        ("", true, false),
    ] {
        let mut module = llvm_parse::parse_module(format!("declare i32 @callee() {attributes}\ndefine void @f() {{\nentry:\n %dead = call i32 @callee()\n ret void\n}}\n")).unwrap();
        let ids = instructions(&module, "f");
        let before = format!("{module:?}");
        assert_eq!(
            module.instruction_may_have_side_effects(ids[0]),
            Ok(side_effects),
            "{attributes}"
        );
        assert_eq!(
            module.instruction_is_removable_if_unused(ids[0]),
            Ok(removable),
            "{attributes}"
        );
        // A return may have no effects but remains structural.
        assert_eq!(module.instruction_may_have_side_effects(ids[1]), Ok(false));
        assert_eq!(module.instruction_is_removable_if_unused(ids[1]), Ok(false));
        assert_eq!(format!("{module:?}"), before);
        let f = function(&module, "f");
        assert_eq!(
            llvm_transform::eliminate_dead_code(&mut module, f),
            Ok(usize::from(removable))
        );
        stable(&module);
    }
}

#[test]
fn callsite_contracts_and_bundles_apply_to_indirect_calls_and_aliases() {
    let mut module = llvm_parse::parse_module("define i32 @pure() nounwind willreturn memory(none) {\nentry:\n ret i32 1\n}\n@alias = alias i32 (), ptr @pure\ndefine void @f(ptr %fp) {\nentry:\n %site = call i32 %fp() nounwind willreturn memory(none)\n %unknown = call i32 %fp()\n %alias = call i32 @alias()\n %alias_site = call i32 @alias() nounwind willreturn memory(none)\n %deopt = call i32 @pure() [\"deopt\"(i32 1)]\n %clobber = call i32 @pure() [\"custom\"()]\n %restricted = call i32 @pure() nounwind willreturn memory(none) [\"custom\"()]\n ret void\n}\n").unwrap();
    let ids = instructions(&module, "f");
    for (&id, removable) in ids
        .iter()
        .zip([true, false, false, true, true, false, true, false])
    {
        assert_eq!(module.instruction_is_removable_if_unused(id), Ok(removable));
    }
    let f = function(&module, "f");
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(4));
    for index in [1, 2, 5, 7] {
        assert!(module.instruction(ids[index]).is_ok());
    }
    stable(&module);
}

#[test]
fn memory_ordering_and_sideeffect_assembly_remain_observable() {
    let mut module = llvm_parse::parse_module("define void @f(ptr %p, ptr %ap) {\nentry:\n %plain = load i32, ptr %p\n %unordered = load atomic i32, ptr %p unordered, align 4\n %acquire = load atomic i32, ptr %p acquire, align 4\n %volatile = load volatile i32, ptr %p\n store i32 1, ptr %p\n fence seq_cst\n %next = va_arg ptr %ap, i32\n call void asm sideeffect \"\", \"\"() nounwind willreturn memory(none)\n call void asm \"\", \"\"() nounwind willreturn memory(none)\n ret void\n}\n").unwrap();
    let ids = instructions(&module, "f");
    for (&id, removable) in ids.iter().zip([
        true, true, false, false, false, false, false, false, true, false,
    ]) {
        assert_eq!(module.instruction_is_removable_if_unused(id), Ok(removable));
    }
    assert_eq!(module.instruction_may_have_side_effects(ids[7]), Ok(true));
    let f = function(&module, "f");
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(3));
    stable(&module);
}

#[test]
fn eh_structure_and_debug_control_calls_are_not_removed_by_generic_queries() {
    let mut module = llvm_parse::parse_module("declare i32 @pure() nounwind willreturn memory(none)\ndeclare i32 @personality(...)\ndeclare token @llvm.experimental.convergence.entry() nounwind willreturn memory(none)\ndeclare void @llvm.dbg.value(metadata, metadata, metadata) nounwind willreturn memory(none)\ndefine void @f() convergent personality ptr @personality {\nentry:\n %token = call token @llvm.experimental.convergence.entry()\n call void @llvm.dbg.value(metadata i32 1, metadata !0, metadata !DIExpression())\n %inv = invoke i32 @pure() to label %normal unwind label %exception\nnormal:\n ret void\nexception:\n %lp = landingpad { ptr, i32 } cleanup\n resume { ptr, i32 } %lp\n}\n!0 = !{!\"variable\"}\n").unwrap();
    for id in instructions(&module, "f") {
        assert_eq!(module.instruction_is_removable_if_unused(id), Ok(false));
    }
    let f = function(&module, "f");
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(0));
    stable(&module);
}

#[test]
fn live_pure_results_survive_while_debug_only_results_become_undef() {
    let mut module = llvm_parse::parse_module("declare i32 @pure() nounwind willreturn memory(none)\ndefine i32 @f() {\nentry:\n %debug_only = call i32 @pure()\n #dbg_value(i32 %debug_only, !0, !DIExpression(), !1)\n %live = call i32 @pure()\n ret i32 %live\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n").unwrap();
    let ids = instructions(&module, "f");
    let f = function(&module, "f");
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(1));
    assert!(module.instruction(ids[0]).is_err());
    assert!(module.instruction(ids[1]).is_ok());
    assert!(
        llvm_print::print_module(&module)
            .unwrap()
            .contains("#dbg_value(i32 undef,")
    );
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn native_contract_edits_and_checked_handles_work_without_source_construction() {
    let mut module = Module::new();
    let callee = module
        .add_function_signature("callee", Type::Integer(32), false, true)
        .unwrap();
    let callee_value = module.function(callee).unwrap().value;
    let f = module.add_function("f");
    let block = module.append_block(f, Some("entry".into())).unwrap();
    let call = module
        .append_instruction_with_operands(
            block,
            Opcode::Call,
            Some((TypeRef::I32, Some("unused".into()))),
            InstructionData::Call(Some(CallProperties::new(TypeRef::I32, vec![]))),
            &[callee_value],
        )
        .unwrap();
    module
        .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
        .unwrap();
    assert_eq!(module.instruction_is_removable_if_unused(call), Ok(false));
    module
        .set_function_attributes(
            callee,
            vec![
                Attribute::Flag(AttributeKind::NoUnwind),
                Attribute::Flag(AttributeKind::WillReturn),
                Attribute::Memory(MemoryEffects::none()),
            ],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.instruction_is_removable_if_unused(call), Ok(true));
    assert_eq!(module.instruction_may_have_side_effects(call), Ok(false));
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(
        Module::new().instruction_is_removable_if_unused(call),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        Module::new().instruction_may_have_side_effects(call),
        Err(IrError::ForeignHandle)
    );
    let target = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    module.clear_operand(target).unwrap();
    assert_eq!(
        module.instruction_is_removable_if_unused(call),
        Err(IrError::BrokenLink)
    );
    module.set_operand(target, callee_value).unwrap();
    stable(&module);
    assert_eq!(llvm_transform::eliminate_dead_code(&mut module, f), Ok(1));
    assert_eq!(
        module.instruction_is_removable_if_unused(call),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(
        module.instruction_may_have_side_effects(call),
        Err(IrError::InvalidHandle)
    );
    stable(&module);
}
