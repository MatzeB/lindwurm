use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    AtomicOrdering, Attribute, AttributeKind, CastProperties, FastMathFlags, GepProperties,
    InstructionData, IntegerFlags, IrError, MemoryProperties, Module, Opcode, Type,
};
use llparse::{llvm_parse, llvm_print};

fn stable(module: &Module) -> String {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse(&text).unwrap()).unwrap(),
        text
    );
    text
}

#[test]
fn arithmetic_rewrite_keeps_result_debug_records_slots_and_position() {
    let mut module = llvm_parse::parse(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let (_, function) = module.functions().next().unwrap();
    let x = function.arguments()[0];
    let order = function.use_list_orders()[0];
    let block = function.blocks()[0];
    let positions = module.block(block).unwrap().instructions().to_vec();
    let instruction = positions[0];
    let result = module.instruction(instruction).unwrap().result.unwrap();
    let result_uses = module.value(result).unwrap().uses().to_vec();
    let original_data = module.instruction(instruction).unwrap().data().clone();
    let slots = module.instruction(instruction).unwrap().operands().to_vec();
    let original_values: Vec<_> = slots
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect();
    let metadata = module.instruction(instruction).unwrap().metadata().to_vec();
    let before = stable(&module);
    module
        .rewrite_instruction(
            instruction,
            Opcode::Mul,
            original_data.clone(),
            &original_values,
        )
        .unwrap();
    assert_eq!(stable(&module), before);
    assert!(module.use_list_order_is_active(order).unwrap());
    assert_eq!(
        module.instruction(instruction).unwrap().metadata(),
        metadata
    );
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    module
        .rewrite_instruction(instruction, Opcode::Shl, original_data, &[x, two])
        .unwrap();
    assert_eq!(
        module.instruction(instruction).unwrap().result,
        Some(result)
    );
    assert_eq!(module.name_str(result).unwrap(), Some("r"));
    assert_eq!(module.value(result).unwrap().uses(), result_uses);
    assert_eq!(module.instruction(instruction).unwrap().operands(), slots);
    assert_eq!(module.block(block).unwrap().instructions(), positions);
    assert_eq!(
        module
            .instruction(instruction)
            .unwrap()
            .metadata()
            .iter()
            .map(|a| a.kind.as_bytes())
            .collect::<Vec<_>>(),
        vec![b"dbg".as_slice(), b"annotation".as_slice()]
    );
    assert!(!module.use_list_order_is_active(order).unwrap());
    assert!(stable(&module).contains("%r = shl nsw i32 %x, 2"));
}

#[test]
fn rewrites_can_shrink_and_grow_arity_without_reusing_retired_slots() {
    let mut module = llvm_parse::parse("define i32 @f(i1 %c, i32 %x, i32 %y) {\nentry:\n  %r = select i1 %c, i32 %x, i32 %y\n  ret i32 %r\n}\n").unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [c, x, y] = <[_; 3]>::try_from(f.arguments()).unwrap();
    let id = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let result = module.instruction(id).unwrap().result;
    module
        .rewrite_instruction(id, Opcode::Freeze, InstructionData::Plain, &[x])
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().operands(), &slots[..1]);
    assert_eq!(module.operand(slots[1]), Err(IrError::InvalidHandle));
    assert_eq!(module.operand(slots[2]), Err(IrError::InvalidHandle));
    stable(&module);
    module
        .rewrite_instruction(
            id,
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[x, y],
        )
        .unwrap();
    let second = module.instruction(id).unwrap().operands()[1];
    assert!(!slots.contains(&second));
    module
        .rewrite_instruction(
            id,
            Opcode::Select,
            InstructionData::Select(FastMathFlags::default()),
            &[c, y, x],
        )
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().result, result);
    assert_eq!(
        module.instruction(id).unwrap().operands()[..2],
        [slots[0], second]
    );
    assert!(stable(&module).contains("select i1 %c, i32 %y, i32 %x"));
}

#[test]
fn rejected_rewrites_restore_links_use_order_metadata_and_property_state() {
    let mut module = llvm_parse::parse(include_str!("../fixtures/value_graph_rewrite.ll")).unwrap();
    let (_, f) = module.functions().next().unwrap();
    let x = f.arguments()[0];
    let y = f.arguments()[1];
    let order = f.use_list_orders()[0];
    let id = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let before = stable(&module);
    let slots = module.instruction(id).unwrap().operands().to_vec();
    let x_uses = module.value(x).unwrap().uses().to_vec();
    let y_uses = module.value(y).unwrap().uses().to_vec();
    let boolean = module
        .add_constant_value(Type::Integer(1), llparse::llvm_ir::Constant::Bool(true))
        .unwrap();
    for (opcode, data, values, error) in [
        (
            Opcode::Add,
            InstructionData::Plain,
            vec![x, y],
            IrError::InvalidInstructionData,
        ),
        (
            Opcode::Shl,
            InstructionData::IntegerArithmetic(IntegerFlags {
                exact: true,
                ..Default::default()
            }),
            vec![x, y],
            IrError::InvalidFlags,
        ),
        (
            Opcode::Freeze,
            InstructionData::Plain,
            vec![boolean],
            IrError::TypeMismatch,
        ),
        (
            Opcode::Select,
            InstructionData::Select(FastMathFlags::default()),
            vec![x, x, y],
            IrError::TypeMismatch,
        ),
        (
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            vec![x],
            IrError::InvalidOperandCount,
        ),
        (
            Opcode::GetElementPtr,
            InstructionData::GetElementPtr(None),
            vec![x],
            IrError::TypeMismatch,
        ),
    ] {
        assert_eq!(
            module.rewrite_instruction(id, opcode, data, &values),
            Err(error)
        );
        assert_eq!(module.instruction(id).unwrap().operands(), slots);
        assert_eq!(module.value(x).unwrap().uses(), x_uses);
        assert_eq!(module.value(y).unwrap().uses(), y_uses);
        assert!(module.use_list_order_is_active(order).unwrap());
        assert_eq!(stable(&module), before);
    }
}

#[test]
fn property_and_operand_rewrites_bind_types_and_rollback_invalid_gep_paths() {
    let mut module = llvm_parse::parse("%S = type { i32, i32 }\ndefine ptr @f(ptr %p) {\nentry:\n  %r = bitcast ptr %p to ptr\n  ret ptr %r\n}\n").unwrap();
    let (_, f) = module.functions().next().unwrap();
    let p = f.arguments()[0];
    let id = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let slot = module.instruction(id).unwrap().operands()[0];
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let named = module.intern(Type::Named("S".into()));
    let properties = GepProperties {
        source_element_type: named,
        inbounds: true,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: false,
    };
    let before = stable(&module);
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::GetElementPtr,
            InstructionData::GetElementPtr(Some(properties.clone())),
            &[p, zero, two]
        ),
        Err(IrError::InvalidGep)
    );
    assert_eq!(stable(&module), before);
    module
        .rewrite_instruction(
            id,
            Opcode::GetElementPtr,
            InstructionData::GetElementPtr(Some(properties)),
            &[p, zero, one],
        )
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().operands()[0], slot);
    assert!(matches!(
        module.ty(module
            .instruction(id)
            .unwrap()
            .gep_properties()
            .unwrap()
            .source_element_type),
        Type::Identified(_)
    ));
    assert!(stable(&module).contains("getelementptr inbounds %S"));
    module
        .rewrite_instruction(
            id,
            Opcode::BitCast,
            InstructionData::Cast(CastProperties::default()),
            &[p],
        )
        .unwrap();
    stable(&module);
}

#[test]
fn void_memory_rewrites_retire_slots_and_validate_atomic_properties() {
    let mut module = llvm_parse::parse("define void @f(ptr %p, i32 %x) {\nentry:\n  store i32 %x, ptr %p, align 4\n  fence seq_cst\n  ret void\n}\n").unwrap();
    let (_, f) = module.functions().next().unwrap();
    let [p, x] = <[_; 2]>::try_from(f.arguments()).unwrap();
    let instructions = module.block(f.blocks()[0]).unwrap().instructions().to_vec();
    let id = instructions[0];
    let fence = module.instruction(instructions[1]).unwrap().data().clone();
    let old_slots = module.instruction(id).unwrap().operands().to_vec();
    module
        .rewrite_instruction(id, Opcode::Fence, fence, &[])
        .unwrap();
    assert!(module.instruction(id).unwrap().operands().is_empty());
    for &slot in &old_slots {
        assert_eq!(module.operand(slot), Err(IrError::InvalidHandle));
    }
    stable(&module);
    module
        .rewrite_instruction(
            id,
            Opcode::Store,
            InstructionData::Memory(MemoryProperties::default()),
            &[x, p],
        )
        .unwrap();
    assert!(
        module
            .instruction(id)
            .unwrap()
            .operands()
            .iter()
            .all(|slot| !old_slots.contains(slot))
    );
    assert!(stable(&module).contains("store i32 %x, ptr %p"));
    let before = stable(&module);
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Store,
            InstructionData::Memory(MemoryProperties {
                alignment: Some(3),
                ..Default::default()
            }),
            &[x, p]
        ),
        Err(IrError::InvalidAlignment)
    );
    assert_eq!(stable(&module), before);
    let mut invalid_fence = module
        .instruction(instructions[1])
        .unwrap()
        .fence_properties()
        .unwrap();
    invalid_fence.ordering = AtomicOrdering::Unordered;
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Fence,
            InstructionData::Fence(Some(invalid_fence)),
            &[]
        ),
        Err(IrError::InvalidAtomic)
    );
    assert_eq!(stable(&module), before);

    assert_eq!(
        module.rewrite_instruction(
            instructions[2],
            Opcode::Fence,
            module.instruction(instructions[1]).unwrap().data().clone(),
            &[]
        ),
        Err(IrError::InvalidInstructionRewrite)
    );
}

#[test]
fn calls_can_replace_value_operations_and_require_complete_matching_signatures() {
    let mut module = llvm_parse::parse("declare i32 @callee(i32)\ndefine i32 @f(i32 %x, i32 %y) {\nentry:\n  %r = add i32 %x, %y\n  %prototype = call i32 @callee(i32 %x)\n  ret i32 %r\n}\n").unwrap();
    let callee = module.named_global(b"callee").unwrap();
    let (_, f) = module.functions().nth(1).unwrap();
    let [x, y] = <[_; 2]>::try_from(f.arguments()).unwrap();
    let instructions = module.block(f.blocks()[0]).unwrap().instructions().to_vec();
    let id = instructions[0];
    let mut properties = module
        .instruction(instructions[1])
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let result = module.instruction(id).unwrap().result;
    let slots = module.instruction(id).unwrap().operands().to_vec();
    module
        .rewrite_instruction(
            id,
            Opcode::Call,
            InstructionData::Call(Some(properties.clone())),
            &[callee, x],
        )
        .unwrap();
    assert_eq!(module.instruction(id).unwrap().result, result);
    assert_eq!(module.instruction(id).unwrap().operands(), slots);
    assert!(stable(&module).contains("%r = call i32 @callee(i32 %x)"));
    let before = stable(&module);
    properties.return_type = TypeRef::PTR;
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Call,
            InstructionData::Call(Some(properties)),
            &[callee, x]
        ),
        Err(IrError::TypeMismatch)
    );
    assert_eq!(stable(&module), before);
    module
        .rewrite_instruction(
            id,
            Opcode::Sub,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[y, x],
        )
        .unwrap();
    assert!(stable(&module).contains("%r = sub i32 %y, %x"));
}

#[cfg(debug_assertions)]
#[test]
fn foreign_handles_and_cross_function_inputs_fail_without_changing_the_body() {
    let mut module = llvm_parse::parse("define i32 @f(i32 %x) {\nentry:\n  %r = freeze i32 %x\n  ret i32 %r\n}\ndefine i32 @g(i32 %y) {\nentry:\n  ret i32 %y\n}\n").unwrap();
    let (_, f) = module.functions().next().unwrap();
    let x = f.arguments()[0];
    let id = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let y = module.functions().nth(1).unwrap().1.arguments()[0];
    let mut other = Module::new();
    let foreign = other.add_integer_constant(Type::Integer(32), 1).unwrap();
    let before = stable(&module);
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[x, foreign]
        ),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Add,
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[x, y]
        ),
        Err(IrError::CrossFunction)
    );
    assert_eq!(stable(&module), before);
}

#[test]
fn call_rewrites_cannot_bypass_type_annotations_or_unresolved_attribute_groups() {
    let mut module = llvm_parse::parse("%Opaque = type opaque\ndeclare i32 @callee(ptr)\ndefine i32 @f(ptr %p) {\nentry:\n  %r = call i32 @callee(ptr %p)\n  ret i32 %r\n}\n").unwrap();
    let callee = module.named_global(b"callee").unwrap();
    let (_, f) = module.functions().nth(1).unwrap();
    let p = f.arguments()[0];
    let id = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let original = module
        .instruction(id)
        .unwrap()
        .call_properties()
        .unwrap()
        .clone();
    let mut properties = original.clone();
    let opaque = module.intern(Type::Named("Opaque".into()));
    properties.argument_attributes[0] = vec![Attribute::Type {
        kind: AttributeKind::ByVal,
        ty: opaque,
    }];
    let before = stable(&module);
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Call,
            InstructionData::Call(Some(properties)),
            &[callee, p]
        ),
        Err(IrError::UnsizedType)
    );
    assert_eq!(stable(&module), before);
    let group = module.attribute_group_reference(99);
    let mut properties = original;
    properties.attribute_groups.push(group);
    let before = llvm_print::print_module_unverified(&module).unwrap();
    assert_eq!(
        module.rewrite_instruction(
            id,
            Opcode::Call,
            InstructionData::Call(Some(properties)),
            &[callee, p]
        ),
        Err(IrError::InvalidAttribute)
    );
    module.verify_links().unwrap();
    assert_eq!(
        llvm_print::print_module_unverified(&module).unwrap(),
        before
    );
    assert!(module.attribute_group(group).unwrap().attributes.is_none());
    module
        .define_attribute_group(99, vec![Attribute::Flag(AttributeKind::NoUnwind)])
        .unwrap();
    assert!(module.call_attributes(id).unwrap().is_empty());
    stable(&module);
}
