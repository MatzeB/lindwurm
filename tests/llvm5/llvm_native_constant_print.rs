use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, ConstantPredicate, IcmpPredicate, InstructionData, IntegerFlags, IrError,
    MetadataNodeData, MetadataValue, Module, Opcode, ScalarConstantFold, Type, UseListTarget,
    ValueId,
};
use llparse::{llvm_parse, llvm_print};

fn global(module: &mut Module, name: &str, value: ValueId) {
    let ty = module.value(value).unwrap().ty;
    let id = module.add_global_definition(name, ty, false).unwrap();
    module.set_global_initializer(id, Some(value)).unwrap();
}
fn binary(module: &mut Module, bits: u32, opcode: Opcode, a: i64, b: i64) -> ValueId {
    let ty = Type::Integer(bits);
    let a = module.add_integer_constant(ty.clone(), a).unwrap();
    let b = module.add_integer_constant(ty.clone(), b).unwrap();
    module
        .add_binary_constant(ty, opcode, IntegerFlags::default(), [a, b])
        .unwrap()
}
fn hint(module: &mut Module, value: ValueId) {
    let scope = module.value_function(value).unwrap();
    let id = module.reserve_use_list_order(scope, vec![1, 0]).unwrap();
    module
        .set_use_list_target(id, UseListTarget::Value(value))
        .unwrap();
}
fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let before = format!("{module:?}");
    let output = llvm_print::print_module(module).unwrap();
    assert_eq!(format!("{module:?}"), before);
    let parsed = llvm_parse::parse_module(&output).unwrap();
    assert_eq!(llvm_print::print_module(&parsed).unwrap(), output);
    output
}

#[test]
fn scalar_arithmetic_comparison_poison_and_float_bits_print_canonically_without_edits() {
    let mut module = Module::new();
    let wrapped = binary(&mut module, 8, Opcode::Add, 127, 1);
    assert_eq!(
        module.fold_scalar_constant(wrapped),
        Ok(ScalarConstantFold::Literal(Constant::Integer(
            (-128).into()
        )))
    );
    global(&mut module, "wrapped", wrapped);
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let cmp = module
        .add_compare_constant(ConstantPredicate::Integer(IcmpPredicate::Eq), [zero, zero])
        .unwrap();
    assert_eq!(
        module.fold_scalar_constant(cmp),
        Ok(ScalarConstantFold::Literal(Constant::Bool(true)))
    );
    global(&mut module, "bool", cmp);
    let a = module.add_integer_constant(Type::Integer(8), 127).unwrap();
    let b = module.add_integer_constant(Type::Integer(8), 1).unwrap();
    let poison = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Add,
            IntegerFlags {
                nsw: true,
                ..IntegerFlags::default()
            },
            [a, b],
        )
        .unwrap();
    // LLVM's constant constructors refine literal no-wrap overflow to the
    // wrapped literal. Explicit poison inputs still propagate.
    global(&mut module, "overflow_refinement", poison);
    let poison_input = module
        .add_constant_value(Type::Integer(8), Constant::Poison)
        .unwrap();
    let poison = module
        .add_binary_constant(
            Type::Integer(8),
            Opcode::Add,
            IntegerFlags::default(),
            [poison_input, b],
        )
        .unwrap();
    global(&mut module, "poison", poison);
    let bits = module
        .add_integer_constant(Type::Integer(32), 0x8000_0000_u64)
        .unwrap();
    let float = module
        .add_cast_constant(Type::Float, Opcode::BitCast, bits)
        .unwrap();
    assert_eq!(
        module.fold_scalar_constant(float),
        Ok(ScalarConstantFold::Literal(Constant::Floating(0x8000_0000)))
    );
    global(&mut module, "negative_zero", float);
    let output = stable(&module);
    assert!(output.contains("@wrapped = global i8 -128"));
    assert!(output.contains("@bool = global i1 true"));
    assert!(output.contains("@poison = global i8 poison"));
    assert!(!output.contains("bitcast"));
    assert!(!output.contains("add ("));
}

#[test]
fn identity_cast_chains_resolve_to_values_while_symbolic_expressions_stay_structured() {
    let mut module = Module::new();
    let data = module
        .add_global_declaration("data", Type::Integer(8), false)
        .unwrap();
    let value = module.global(data).unwrap().value;
    let mut identity = value;
    for _ in 0..256 {
        identity = module
            .add_cast_constant(
                Type::Pointer { address_space: 0 },
                Opcode::BitCast,
                identity,
            )
            .unwrap();
    }
    global(&mut module, "address", identity);
    let base = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, value)
        .unwrap();
    let five = binary(&mut module, 64, Opcode::Add, 2, 3);
    let symbolic = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [base, five],
        )
        .unwrap();
    assert_eq!(
        module.fold_scalar_constant(symbolic),
        Ok(ScalarConstantFold::Unevaluated)
    );
    global(&mut module, "symbolic", symbolic);
    let output = stable(&module);
    assert!(output.contains("@address = global ptr @data"));
    assert!(output.contains("add (i64 ptrtoint (ptr @data to i64), i64 5)"));
    assert!(!output.contains("bitcast"));
}

#[test]
fn a_folded_target_hint_survives_when_its_source_uses_remain_the_same() {
    let mut module = Module::new();
    let sum = binary(&mut module, 32, Opcode::Add, 2, 3);
    global(&mut module, "a", sum);
    global(&mut module, "b", sum);
    hint(&mut module, sum);
    let output = stable(&module);
    assert!(output.contains("uselistorder i32 5, { 1, 0 }"));
}

#[test]
fn literal_merges_drop_affected_hints_and_preserve_unrelated_argument_hints() {
    let mut module = Module::new();
    let sum = binary(&mut module, 32, Opcode::Add, 2, 3);
    let five = module.add_integer_constant(Type::Integer(32), 5).unwrap();
    for (name, value) in [("a", sum), ("b", sum), ("c", five), ("d", five)] {
        global(&mut module, name, value);
    }
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let x = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let entry = module.append_block(f, Some("entry".into())).unwrap();
    let add = module
        .append_instruction_with_operands(
            entry,
            Opcode::Add,
            Some((TypeRef::I32, Some("v".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[x, x],
        )
        .unwrap();
    let result = module.instruction(add).unwrap().result.unwrap();
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[result],
        )
        .unwrap();
    hint(&mut module, sum);
    hint(&mut module, five);
    hint(&mut module, x);
    let output = stable(&module);
    assert!(!output.contains("uselistorder i32 5"));
    assert!(output.contains("uselistorder i32 %x, { 1, 0 }"));
}

#[test]
fn eliminated_constant_operands_and_unpublished_context_graphs_do_not_leak_hints() {
    for publish in [false, true] {
        let mut module = Module::new();
        let expression = binary(&mut module, 32, Opcode::Add, 7, 7);
        let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
        if publish {
            global(&mut module, "folded", expression);
        }
        hint(&mut module, seven);
        let output = stable(&module);
        assert!(!output.contains("uselistorder"));
        assert!(module.value(expression).is_ok());
        assert_eq!(module.ordinary_uses(seven).unwrap().len(), 2);
    }
}

#[test]
fn metadata_only_expressions_are_normalized_and_their_eliminated_inputs_are_hidden() {
    let mut module = Module::new();
    let expression = binary(&mut module, 32, Opcode::Add, 7, 7);
    let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let node = module.reserve_inline_metadata(false);
    let slot = module.add_metadata_value_operand(node, 0).unwrap();
    module
        .rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::TypedValue {
                    ty: TypeRef::I32,
                    operand: slot,
                }],
            },
            &[(slot, expression)],
        )
        .unwrap();
    module
        .add_named_metadata("folded".into(), vec![node])
        .unwrap();
    hint(&mut module, seven);
    let output = stable(&module);
    assert!(output.contains("i32 14"));
    assert!(!output.contains("uselistorder"));
}

#[test]
fn unsupported_double_double_bitcasts_remain_expressions() {
    let mut module = Module::new();
    let bits = module.add_integer_constant(Type::Integer(128), 1).unwrap();
    let cast = module
        .add_cast_constant(Type::PpcFp128, Opcode::BitCast, bits)
        .unwrap();
    assert_eq!(
        module.fold_scalar_constant(cast),
        Ok(ScalarConstantFold::Unevaluated)
    );
    global(&mut module, "ppc", cast);
    assert!(stable(&module).contains("bitcast (i128 1 to ppc_fp128)"));
}

#[test]
fn rejected_identity_cycle_edits_preserve_canonical_printing() {
    let mut module = Module::new();
    let g = module
        .add_global_declaration("g", Type::Integer(8), false)
        .unwrap();
    let base = module.global(g).unwrap().value;
    let ptr = TypeRef::PTR;
    let a = module
        .add_cast_constant(ptr, Opcode::BitCast, base)
        .unwrap();
    let b = module.add_cast_constant(ptr, Opcode::BitCast, a).unwrap();
    global(&mut module, "cycle", b);
    let slot = module.value(a).unwrap().constant().unwrap().operands()[0];
    let before = stable(&module);
    let state = format!("{module:?}");
    assert_eq!(module.set_operand(slot, b), Err(IrError::InvalidConstant));
    assert_eq!(format!("{module:?}"), state);
    assert_eq!(stable(&module), before);
}

#[test]
fn merging_symbolic_parents_after_child_folding_does_not_emit_phantom_use_hints() {
    let mut module = Module::new();
    let data = module
        .add_global_declaration("data", Type::Integer(8), false)
        .unwrap();
    let base = module.global(data).unwrap().value;
    let address = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, base)
        .unwrap();
    let folded = binary(&mut module, 64, Opcode::Add, 2, 3);
    let five = module.add_integer_constant(Type::Integer(64), 5).unwrap();
    let a = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [address, folded],
        )
        .unwrap();
    let b = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [address, five],
        )
        .unwrap();
    assert_ne!(a, b);
    global(&mut module, "a", a);
    global(&mut module, "b", b);
    hint(&mut module, address);
    let output = stable(&module);
    assert!(!output.contains("uselistorder"));
}

#[test]
fn unverified_printing_retains_numbered_metadata_references_during_staging() {
    let mut module = Module::new();
    let g = module
        .add_global_declaration("g", Type::Integer(8), false)
        .unwrap();
    let pending = module.metadata_reference(42);
    let md_tag = module.metadata_kinds.register("tag");
    module.attach_global_metadata(g, md_tag, pending).unwrap();
    module.verify_links().unwrap();
    assert_eq!(
        llvm_print::print_module(&module),
        Err(IrError::InvalidMetadata)
    );
    let before = format!("{module:?}");
    let diagnostic = llvm_print::print_module_unverified(&module).unwrap();
    assert!(diagnostic.contains("!tag !42"));
    assert!(!diagnostic.contains("!42 ="));
    assert_eq!(format!("{module:?}"), before);
    module
        .define_metadata(
            42,
            false,
            MetadataNodeData::Tuple {
                operands: vec![MetadataValue::String(b"done".to_vec().into())],
            },
        )
        .unwrap();
    assert!(stable(&module).contains("!42 = !{!\"done\"}"));

    let mut anonymous = Module::new();
    let g = anonymous
        .add_global_declaration("g", Type::Integer(8), false)
        .unwrap();
    let pending = anonymous.reserve_inline_metadata(false);
    let md_tag = anonymous.metadata_kinds.register("tag");
    anonymous
        .attach_global_metadata(g, md_tag, pending)
        .unwrap();
    assert_eq!(
        llvm_print::print_module_unverified(&anonymous),
        Err(IrError::InvalidMetadata)
    );
}
