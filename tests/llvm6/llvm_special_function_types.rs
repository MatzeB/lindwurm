use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};
const SOURCE: &str = include_str!("../fixtures/special_function_types.ll");
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn calls(module: &Module) -> Vec<InstructionId> {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks())
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .filter(|&i| module.instruction(i).unwrap().opcode.is_call_like())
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
fn ordinary_function_construction_and_signature_edits_reject_special_types_before_allocation() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("ordinary", Type::Void, false, true)
        .unwrap();
    for ty in [Type::Token, Type::X86Amx] {
        module.intern(ty.clone());
        let before = format!("{module:?}");
        assert_eq!(
            module.add_function_signature("bad", ty.clone(), false, true),
            Err(IrError::InvalidType)
        );
        assert_eq!(
            module.set_function_return_type(f, ty),
            Err(IrError::InvalidType)
        );
        assert_eq!(format!("{module:?}"), before);
    }
    for ty in [Type::Metadata, Type::Token, Type::X86Amx] {
        module.intern(ty.clone());
        let before = format!("{module:?}");
        assert_eq!(module.add_argument(f, ty, None), Err(IrError::InvalidType));
        assert_eq!(format!("{module:?}"), before);
    }
    let ty = Type::Function {
        result: TypeRef::TOKEN,
        parameters: vec![
            TypeRef::METADATA,
            TypeRef::TOKEN,
            module.types().lookup(&Type::X86Amx).unwrap(),
        ],
        variadic: false,
    };
    // The generic type representation must still express intrinsic prototypes.
    assert!(module.validate_type(&ty).is_ok());
    stable(&module);
}

#[test]
fn intrinsic_namespace_allows_special_signatures_but_renaming_or_clearing_it_is_checked() {
    let mut module = Module::new();
    let f = module
        .add_function_signature("llvm.unknown", Type::Token, false, true)
        .unwrap();
    for ty in [Type::Metadata, Type::Token, Type::X86Amx] {
        module.add_argument(f, ty, None).unwrap();
    }
    module.set_function_return_type(f, Type::X86Amx).unwrap();
    let value = module.function(f).unwrap().value;
    let before = format!("{module:?}");
    for name in [None, Some("ordinary".into())] {
        assert_eq!(module.set_name(value, name), Err(IrError::InvalidType));
        assert_eq!(format!("{module:?}"), before);
    }
    module.set_name(value, Some("llvm.other".into())).unwrap();
    stable(&module);
}

#[test]
fn verified_sources_reject_invalid_boundaries_while_unverified_ir_stays_inspectable() {
    for ty in ["metadata", "token", "x86_amx"] {
        let source = format!("declare void @ordinary({ty})\n");
        assert_eq!(
            llvm_parse::parse_module_unverified(&source)
                .unwrap()
                .verify(),
            Err(IrError::InvalidType)
        );
        assert!(llvm_parse::parse_module(&source).is_err());
    }
    for ty in ["token", "x86_amx"] {
        let source = format!("define void @f(ptr %fp) {{ %r = call {ty} %fp()\n ret void }}");
        assert_eq!(
            llvm_parse::parse_module_unverified(&source)
                .unwrap()
                .verify(),
            Err(IrError::InvalidCall)
        );
        assert!(llvm_parse::parse_module(&source).is_err());
    }
    stable(&llvm_parse::parse_module(SOURCE).unwrap());
}

#[test]
fn indirect_callee_edits_and_dependent_constant_edits_restore_exact_graphs() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let call = calls(&module)[0];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let original = module.operand(slot).unwrap().value.unwrap();
    let f = function(&module, "f");
    let fp = module.function(f).unwrap().arguments()[0];
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let root = module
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
            vec![original, zero],
        )
        .unwrap();
    module.set_operand(slot, root).unwrap();
    let base = module
        .value(root)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()[0];
    let ordinary = module
        .function(function(&module, "ordinary.fixed"))
        .unwrap()
        .value;
    let before = format!("{module:?}");
    assert_eq!(module.set_operand(slot, fp), Err(IrError::InvalidCall));
    assert_eq!(
        module.set_operand(base, ordinary),
        Err(IrError::InvalidCall)
    );
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}

#[test]
fn joint_edits_can_move_special_arguments_from_fixed_to_variadic_positions() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let call = calls(&module)[2];
    let original = module.instruction(call).unwrap();
    let old = original.call_properties().unwrap().clone();
    let values: Vec<_> = original
        .operands()
        .iter()
        .map(|&s| module.operand(s).unwrap().value.unwrap())
        .collect();
    let fp = module.function(function(&module, "f")).unwrap().arguments()[0];
    let before = format!("{module:?}");
    assert_eq!(
        module.set_operand(original.call_operands().unwrap().callee, fp),
        Err(IrError::InvalidCall)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = old;
    properties.function_type = Some(
        module
            .types()
            .lookup(&Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: true,
            })
            .unwrap(),
    );
    let mut replacement = values;
    replacement[0] = fp;
    module
        .set_call_properties_and_operands(call, properties, &replacement)
        .unwrap();
    stable(&module);
}

#[test]
fn complete_native_constructors_reject_bad_calls_and_staged_links_remain_repairable() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let f = function(&module, "f");
    let b = module.function(f).unwrap().blocks()[0];
    let fp = module.function(f).unwrap().arguments()[0];
    let none = module
        .add_constant_value(Type::Token, Constant::TokenNone)
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.append_instruction_with_operands(
            b,
            Opcode::Call,
            None,
            InstructionData::Call(Some(CallProperties::new(
                TypeRef::VOID,
                vec![TypeRef::TOKEN]
            ))),
            &[fp, none]
        ),
        Err(IrError::InvalidCall)
    );
    assert_eq!(format!("{module:?}"), before);
    let call = calls(&module)[0];
    let slot = module
        .instruction(call)
        .unwrap()
        .call_operands()
        .unwrap()
        .callee;
    let original = module.clear_operand(slot).unwrap().unwrap();
    let properties = module
        .instruction(call)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    module.set_call_properties(call, properties).unwrap();
    assert!(module.verify().is_err());
    module.set_operand(slot, original).unwrap();
    stable(&module);
}
