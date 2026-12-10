use llparse::llvm_ir::{
    Attribute, AttributeKind, CallProperties, FunctionId, InlineAsmProperties, InstructionId,
    IrError, Module, OperandBundle, OperandBundleKind as Bundle, Type, ValueId,
};
use llparse::{llvm_parse, llvm_print};

const SOURCE: &str = include_str!("../fixtures/call_edits.ll");
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn call(module: &Module, name: &str) -> InstructionId {
    let f = module.function(function(module, name)).unwrap();
    module.block(f.blocks()[0]).unwrap().instructions()[0]
}
fn data(module: &Module, call: InstructionId) -> (CallProperties, Vec<ValueId>) {
    let instruction = module.instruction(call).unwrap();
    let roles = instruction.call_operands().unwrap();
    (
        instruction.call_properties().unwrap().clone(),
        std::iter::once(roles.callee)
            .chain(roles.arguments.iter().copied())
            .chain(roles.bundle_inputs.iter().copied())
            .map(|slot| module.operand(slot).unwrap().value.unwrap())
            .collect(),
    )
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
fn invoke_edits_preserve_edge_slots_result_phi_links_metadata_and_surviving_roles() {
    let source = SOURCE.replace("  uselistorder i32 %x, {3, 2, 1, 0}\n", "");
    let mut module = llvm_parse::parse_module(&source).unwrap();
    let id = call(&module, "invoker");
    let f = function(&module, "invoker");
    let args = module.function(f).unwrap().arguments().to_vec();
    let [x, y] = <[_; 2]>::try_from(args).unwrap();
    let before = stable(&module);
    let instruction = module.instruction(id).unwrap();
    let result = instruction.result.unwrap();
    let result_uses = module.value(result).unwrap().uses().to_vec();
    let parent = instruction.parent;
    let positions = module.block(parent).unwrap().instructions().to_vec();
    let metadata = instruction.metadata().to_vec();
    let old = instruction.call_operands().unwrap();
    let callee_slot = old.callee;
    let argument_slot = old.arguments[0];
    let bundle_slot = old.bundle_inputs[0];
    let edges = old.destinations.to_vec();
    let successors = module.successors(parent).unwrap();
    let (original, values) = data(&module, id);
    let mut properties = original.clone();
    properties.argument_types = vec![Type::Integer(64), Type::Integer(32)];
    properties.argument_attributes = vec![vec![], vec![]];
    properties.operand_bundles = vec![
        OperandBundle::new(Bundle::Deopt, vec![Type::Integer(32), Type::Integer(64)]),
        OperandBundle {
            tag: b"extra".to_vec(),
            input_types: vec![Type::Integer(32)],
        },
    ];
    let wide = module.named_global(b"wide").unwrap();
    let old_indices: Vec<_> = edges
        .iter()
        .map(|&slot| module.operand(slot).unwrap().index)
        .collect();
    assert_eq!(
        module.set_call_properties_and_operands(id, properties.clone(), &[wide, x, x, x, y, x]),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(stable(&module), before);
    assert_eq!(module.successors(parent).unwrap(), successors);
    assert_eq!(
        edges
            .iter()
            .map(|&slot| module.operand(slot).unwrap().index)
            .collect::<Vec<_>>(),
        old_indices
    );
    module
        .set_call_properties_and_operands(id, properties.clone(), &[wide, y, x, x, y, x])
        .unwrap();
    let instruction = module.instruction(id).unwrap();
    let current = instruction.call_operands().unwrap();
    assert_eq!(current.callee, callee_slot);
    assert_eq!(current.arguments[0], argument_slot);
    assert_eq!(current.bundle_inputs[0], bundle_slot);
    assert_eq!(current.destinations, edges);
    assert_eq!(instruction.result, Some(result));
    assert_eq!(instruction.metadata(), metadata);
    assert_eq!(module.block(parent).unwrap().instructions(), positions);
    assert_eq!(module.value(result).unwrap().uses(), result_uses);
    assert_eq!(module.successors(parent).unwrap(), successors);
    for (index, &slot) in instruction.operands().iter().enumerate() {
        assert_eq!(module.operand(slot).unwrap().index, index);
    }
    let allocated = [
        current.arguments[1],
        current.bundle_inputs[1],
        current.bundle_inputs[2],
    ];
    stable(&module);
    module
        .set_call_properties_and_operands(id, original.clone(), &values)
        .unwrap();
    assert_eq!(stable(&module), before);
    for &slot in &allocated {
        assert_eq!(module.operand(slot), Err(IrError::InvalidHandle));
    }
    module
        .set_call_properties_and_operands(id, properties, &[wide, y, x, x, y, x])
        .unwrap();
    let current = module.instruction(id).unwrap().call_operands().unwrap();
    assert!(
        current
            .arguments
            .iter()
            .chain(current.bundle_inputs)
            .all(|slot| !allocated.contains(slot))
    );
    assert_eq!(current.destinations, edges);
    stable(&module);
}

#[test]
fn callbr_arguments_and_bundles_can_grow_without_reallocating_indirect_edges() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/callbr_result_edges.ll")).unwrap();
    let id = call(&module, "f");
    let (original, values) = data(&module, id);
    let edges = module
        .instruction(id)
        .unwrap()
        .call_operands()
        .unwrap()
        .destinations
        .to_vec();
    let result = module.instruction(id).unwrap().result;
    let uses = module.value(result.unwrap()).unwrap().uses().to_vec();
    let asm = module
        .add_inline_asm(
            Type::Function {
                result: Box::new(Type::Integer(32)),
                parameters: vec![Type::Integer(32)],
                variadic: false,
            },
            0,
            InlineAsmProperties {
                constraints: b"=r,r,!i".to_vec(),
                ..InlineAsmProperties::default()
            },
        )
        .unwrap();
    let callee = module.inline_asm(asm).unwrap().value;
    let seven = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    let mut properties = original.clone();
    properties.argument_types.push(Type::Integer(32));
    properties.argument_attributes.push(vec![]);
    properties.operand_bundles.push(OperandBundle {
        tag: b"custom".to_vec(),
        input_types: vec![Type::Integer(32)],
    });
    module
        .set_call_properties_and_operands(id, properties, &[callee, seven, seven])
        .unwrap();
    let instruction = module.instruction(id).unwrap();
    assert_eq!(instruction.call_operands().unwrap().destinations, edges);
    assert_eq!(instruction.result, result);
    assert_eq!(module.value(result.unwrap()).unwrap().uses(), uses);
    stable(&module);
    module
        .set_call_properties_and_operands(id, original, &values)
        .unwrap();
    assert_eq!(
        module
            .instruction(id)
            .unwrap()
            .call_operands()
            .unwrap()
            .destinations,
        edges
    );
    stable(&module);
}

#[test]
fn noops_keep_use_order_hints_and_real_edits_invalidate_them() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module, "ordinary");
    let (properties, values) = data(&module, id);
    let f = module.function(function(&module, "ordinary")).unwrap();
    let hint = f.use_list_orders()[0];
    let x = f.arguments()[0];
    let uses = module.value(x).unwrap().uses().to_vec();
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let before = stable(&module);
    module
        .set_call_properties_and_operands(id, properties.clone(), &values)
        .unwrap();
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.value(x).unwrap().uses(), uses);
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    assert_eq!(stable(&module), before);
    let mut properties = properties;
    properties.operand_bundles[0].tag = b"custom".to_vec();
    module
        .set_call_properties_and_operands(id, properties, &values)
        .unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    stable(&module);
}

#[test]
fn invalid_call_contracts_cannot_partially_replace_properties_or_slots() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module, "ordinary");
    let (original, values) = data(&module, id);
    let before = stable(&module);
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let mut properties = original.clone();
    properties
        .operand_bundles
        .push(OperandBundle::new(Bundle::Kcfi, vec![Type::Integer(32)]));
    let mut dynamic_key = values.clone();
    dynamic_key.push(values[1]);
    assert_eq!(
        module.set_call_properties_and_operands(id, properties, &dynamic_key),
        Err(IrError::InvalidCall)
    );
    let mut properties = original.clone();
    properties.return_type = Type::Integer(64);
    assert_eq!(
        module.set_call_properties_and_operands(id, properties, &values),
        Err(IrError::TypeMismatch)
    );
    let mut properties = original.clone();
    properties.argument_attributes[0] = vec![Attribute::Flag(AttributeKind::ImmArg)];
    assert_eq!(
        module.set_call_properties_and_operands(id, properties, &values),
        Err(IrError::InvalidAttribute)
    );
    assert_eq!(
        module.set_call_properties_and_operands(id, original, &values[..values.len() - 1]),
        Err(IrError::InvalidOperandCount)
    );
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    assert_eq!(stable(&module), before);
}

#[test]
fn cross_function_foreign_and_non_call_edits_are_rejected() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let other = llvm_parse::parse_module(SOURCE).unwrap();
    let id = call(&module, "ordinary");
    let (properties, values) = data(&module, id);
    let before = stable(&module);
    let mut cross = values.clone();
    cross[1] = module
        .function(function(&module, "invoker"))
        .unwrap()
        .arguments()[0];
    assert_eq!(
        module.set_call_properties_and_operands(id, properties.clone(), &cross),
        Err(IrError::CrossFunction)
    );
    let mut foreign = values.clone();
    foreign[0] = other.named_global(b"old").unwrap();
    assert_eq!(
        module.set_call_properties_and_operands(id, properties.clone(), &foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.set_call_properties_and_operands(
            call(&other, "ordinary"),
            properties.clone(),
            &values
        ),
        Err(IrError::ForeignHandle)
    );
    let ret = module
        .block(module.instruction(id).unwrap().parent)
        .unwrap()
        .instructions()[2];
    assert_eq!(
        module.set_call_properties_and_operands(ret, properties, &values),
        Err(IrError::InvalidCall)
    );
    assert_eq!(stable(&module), before);
}
