use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{DataLayout, GepProperties, IrError, Module, Opcode, Type, decompose_gep};
use llparse::{llvm_parse, llvm_print};
use llvm_parse::parse_type;

fn properties(module: &mut Module, source: &str) -> GepProperties {
    GepProperties {
        source_element_type: module.intern(&parse_type(source).unwrap().0),
        inbounds: false,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: false,
    }
}

#[test]
fn complete_gep_property_edits_check_paths_and_preserve_links_and_use_orders() {
    let source = "%Opaque = type opaque\ndefine ptr @f(ptr %base) {\nentry:\n  %g = getelementptr { i32, [2 x i8] }, ptr %base, i64 0, i32 1, i64 1\n  %other = getelementptr i8, ptr %base, i64 2\n  ret ptr %g\n  uselistorder ptr %base, { 1, 0 }\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let order = function.use_list_orders()[0];
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(gep).unwrap().result;
    let original = module
        .instruction(gep)
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    let slots = module.instruction(gep).unwrap().operands().to_vec();
    let links: Vec<_> = slots
        .iter()
        .map(|&slot| {
            let value = module.operand(slot).unwrap().value.unwrap();
            (slot, value, module.value(value).unwrap().uses().to_vec())
        })
        .collect();
    let before = llvm_print::print_module(&module).unwrap();
    for (new_type, expected) in [
        ("i32", IrError::InvalidGep),
        ("{ i32 }", IrError::InvalidGep),
        ("%Opaque", IrError::UnsizedType),
        ("%Missing", IrError::InvalidType),
        ("{ i32, <vscale x 4 x i8> }", IrError::UnsizedType),
        (
            "{ <vscale x 4 x i8>, <vscale x 4 x i8> }",
            IrError::InvalidGep,
        ),
    ] {
        assert_eq!(
            {
                let p = properties(&mut module, new_type);
                module.set_gep_properties(gep, p)
            },
            Err(expected),
            "{new_type}"
        );
        assert_eq!(
            module.instruction(gep).unwrap().gep_properties(),
            Some(&original)
        );
        assert!(module.use_list_order_is_active(order).unwrap());
        assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    }
    let layout = DataLayout::for_module(&module);
    assert_eq!(
        decompose_gep(&module, gep, &layout)
            .unwrap()
            .constant
            .to_string(),
        "5"
    );
    let p = properties(&mut module, "{ i32, [2 x i16] }");
    module.set_gep_properties(gep, p).unwrap();
    assert_eq!(
        decompose_gep(&module, gep, &layout)
            .unwrap()
            .constant
            .to_string(),
        "6"
    );
    assert_eq!(module.instruction(gep).unwrap().result, result);
    assert_eq!(module.instruction(gep).unwrap().operands(), slots);
    for (slot, value, uses) in links {
        assert_eq!(module.operand(slot).unwrap().value, Some(value));
        assert_eq!(module.value(value).unwrap().uses(), uses);
    }
    assert!(module.use_list_order_is_active(order).unwrap());
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("getelementptr { i32, [2 x i16] }"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn gep_properties_can_be_installed_before_inputs_and_named_bodies_exist() {
    let mut module = Module::new();
    let function = module
        .add_function_with_type("f", Type::Pointer { address_space: 0 })
        .unwrap();
    let base = module
        .add_argument(
            function,
            Type::Pointer { address_space: 0 },
            Some("base".into()),
        )
        .unwrap();
    let entry = module.append_block(function, Some("entry".into())).unwrap();
    let gep = module
        .append_instruction(
            entry,
            Opcode::GetElementPtr,
            Some((TypeRef::PTR, Some("g".into()))),
            4,
        )
        .unwrap();
    let p = properties(&mut module, "%Pending");
    module.set_gep_properties(gep, p).unwrap();
    let pending = module.declare_struct("Pending").unwrap();
    let bytes = module.intern(&parse_type("[2 x i8]").unwrap().0);
    module
        .define_struct_body(pending, vec![TypeRef::I32, bytes], false)
        .unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let field = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let element = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let slots = module.instruction(gep).unwrap().operands().to_vec();
    module.set_operand(slots[0], base).unwrap();
    let p = properties(&mut module, "%Pending");
    module.set_gep_properties(gep, p).unwrap();
    module
        .set_operands(&[(slots[1], zero), (slots[2], field), (slots[3], element)])
        .unwrap();
    let ret = module
        .append_instruction(entry, Opcode::Ret, None, 1)
        .unwrap();
    module
        .set_operand(
            module.instruction(ret).unwrap().operands()[0],
            module.instruction(gep).unwrap().result.unwrap(),
        )
        .unwrap();
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn valid_scalable_vector_source_edits_remain_supported() {
    let source = "define ptr @f(ptr %base, i64 %index) {\nentry:\n  %g = getelementptr i8, ptr %base, i64 %index\n  ret ptr %g\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let p = properties(&mut module, "<vscale x 4 x i8>");
    module.set_gep_properties(gep, p).unwrap();
    module.verify().unwrap();
    let output = llvm_print::print_module(&module).unwrap();
    assert!(output.contains("getelementptr <vscale x 4 x i8>"));
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[cfg(debug_assertions)]
#[test]
fn atomic_gep_rewrites_validate_the_final_properties_and_operands_and_roll_back_failures() {
    let source = "define ptr @f(ptr %base, ptr %replacement) {\nentry:\n  %g = getelementptr { i32, [2 x i8] }, ptr %base, i64 0, i32 1, i64 1\n  %other = getelementptr i8, ptr %base, i64 2\n  ret ptr %g\n  uselistorder ptr %base, { 1, 0 }\n}\n";
    let mut module = llvm_parse::parse(source).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let replacement = function.arguments()[1];
    let order = function.use_list_orders()[0];
    let gep = module.block(function.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(gep).unwrap().result;
    let original = module
        .instruction(gep)
        .unwrap()
        .gep_properties()
        .unwrap()
        .clone();
    let slots = module.instruction(gep).unwrap().operands().to_vec();
    let values: Vec<_> = slots
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let field_zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let bad_field = module.add_integer_constant(Type::Integer(32), 9).unwrap();
    let snapshots: Vec<_> = values
        .iter()
        .copied()
        .chain([replacement, field_zero, bad_field])
        .map(|value| (value, module.value(value).unwrap().uses().to_vec()))
        .collect();
    let before = llvm_print::print_module(&module).unwrap();
    let new_properties = properties(&mut module, "{ [4 x i16] }");
    assert_eq!(
        module.set_gep_properties(gep, new_properties.clone()),
        Err(IrError::InvalidGep)
    );
    assert_eq!(
        module.set_operand(slots[2], field_zero),
        Err(IrError::InvalidGep)
    );
    let mut changed = values.clone();
    changed[0] = replacement;
    changed[2] = bad_field;
    assert_eq!(
        module.set_gep_properties_and_operands(gep, new_properties.clone(), &changed),
        Err(IrError::InvalidGep)
    );
    assert_eq!(
        module.set_gep_properties_and_operands(gep, new_properties.clone(), &changed[..3]),
        Err(IrError::InvalidOperandCount)
    );
    let mut foreign = Module::new();
    changed[0] = foreign
        .add_constant(Type::Pointer { address_space: 0 })
        .unwrap();
    changed[2] = field_zero;
    assert_eq!(
        module.set_gep_properties_and_operands(gep, new_properties.clone(), &changed),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.instruction(gep).unwrap().gep_properties(),
        Some(&original)
    );
    for (slot, value) in slots.iter().zip(&values) {
        assert_eq!(module.operand(*slot).unwrap().value, Some(*value));
    }
    for (value, uses) in snapshots {
        assert_eq!(module.value(value).unwrap().uses(), uses);
    }
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
    changed[0] = values[0];
    module
        .set_gep_properties_and_operands(gep, new_properties, &changed)
        .unwrap();
    assert_eq!(module.instruction(gep).unwrap().result, result);
    assert_eq!(module.instruction(gep).unwrap().operands(), slots);
    assert_eq!(module.value(field_zero).unwrap().uses(), &[slots[2]]);
    assert!(module.value(values[2]).unwrap().uses().is_empty());
    assert!(!module.use_list_order_is_active(order).unwrap());
    assert_eq!(
        decompose_gep(&module, gep, &DataLayout::for_module(&module))
            .unwrap()
            .constant
            .to_string(),
        "2"
    );
    let output = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&output).unwrap()).unwrap(),
        output
    );
}

#[test]
fn atomic_gep_initialization_restores_unfilled_state_on_failure() {
    let mut module = Module::new();
    let function = module.add_function("f");
    let base = module
        .add_argument(
            function,
            Type::Pointer { address_space: 0 },
            Some("base".into()),
        )
        .unwrap();
    let entry = module.append_block(function, Some("entry".into())).unwrap();
    let gep = module
        .append_instruction(
            entry,
            Opcode::GetElementPtr,
            Some((TypeRef::PTR, Some("g".into()))),
            2,
        )
        .unwrap();
    let p = properties(&mut module, "i8");
    assert_eq!(
        module.set_gep_properties_and_operands(gep, p, &[base, base]),
        Err(IrError::TypeMismatch)
    );
    assert!(module.instruction(gep).unwrap().gep_properties().is_none());
    assert!(
        module
            .instruction(gep)
            .unwrap()
            .operands()
            .iter()
            .all(|&slot| module.operand(slot).unwrap().value.is_none())
    );
    assert!(module.value(base).unwrap().uses().is_empty());
    module.verify_links().unwrap();
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    let p = properties(&mut module, "i8");
    module
        .set_gep_properties_and_operands(gep, p, &[base, zero])
        .unwrap();
    module
        .append_instruction(entry, Opcode::Ret, None, 0)
        .unwrap();
    module.verify().unwrap();
}
