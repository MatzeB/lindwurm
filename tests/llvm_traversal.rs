use llparse::llvm_ir::{
    Constant, IrError, MetadataNodeData, MetadataValue, Opcode, OperandOwner, Type, ValueKind,
};
use llparse::{llvm_parse, llvm_print};
use std::collections::HashSet;

const SOURCE: &str = include_str!("fixtures/use_queries.ll");

#[test]
fn arena_and_owner_traversals_cover_every_live_link_including_non_value_users() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let before = llvm_print::print_module(&module).unwrap();
    let values: Vec<_> = module.values().map(|(id, _)| id).collect();
    let all_values: HashSet<_> = values.iter().copied().collect();
    assert_eq!(all_values.len(), values.len());
    assert_eq!(
        module.values().rev().map(|(id, _)| id).collect::<Vec<_>>(),
        values.iter().rev().copied().collect::<Vec<_>>()
    );
    for (id, value) in module.values() {
        assert!(std::ptr::eq(module.value(id).unwrap(), value));
        assert_ne!(value.kind, ValueKind::Erased);
        let inputs: Vec<_> = module.value_operands(id).unwrap().collect();
        if let Some(owner) = module.value_operand_owner(id).unwrap() {
            assert_eq!(
                module.owner_operands(owner).unwrap().collect::<Vec<_>>(),
                inputs
            );
        } else {
            assert!(inputs.is_empty());
            assert!(matches!(
                value.kind,
                ValueKind::Argument { .. } | ValueKind::Block(_) | ValueKind::InlineAsm(_)
            ));
        }
    }
    let slots: Vec<_> = module.operands().map(|(id, _)| id).collect();
    assert_eq!(
        module
            .operands()
            .rev()
            .map(|(id, _)| id)
            .collect::<Vec<_>>(),
        slots.iter().rev().copied().collect::<Vec<_>>()
    );
    let owners: HashSet<_> = module.operands().map(|(_, slot)| slot.owner).collect();
    assert_eq!(
        owners
            .iter()
            .map(|owner| match owner {
                OperandOwner::Instruction(_) => 0,
                OperandOwner::Global(_) => 1,
                OperandOwner::Function(_) => 2,
                OperandOwner::IndirectSymbol(_) => 3,
                OperandOwner::Constant(_) => 4,
                OperandOwner::Metadata(_) => 5,
                OperandOwner::MetadataAsValue(_) => 6,
                OperandOwner::DebugRecord(_) => 7,
            })
            .collect::<HashSet<_>>()
            .len(),
        8
    );
    let mut visited = HashSet::new();
    for owner in owners {
        let forward = module.owner_operands(owner).unwrap().collect::<Vec<_>>();
        assert_eq!(
            module
                .owner_operands(owner)
                .unwrap()
                .rev()
                .collect::<Vec<_>>(),
            forward.iter().rev().copied().collect::<Vec<_>>()
        );
        for pair in forward.windows(2) {
            assert!(
                module.operand(pair[0]).unwrap().index < module.operand(pair[1]).unwrap().index
            );
        }
        for id in forward {
            assert!(visited.insert(id), "one physical slot belongs to one owner");
            let operand = module.operand(id).unwrap();
            assert_eq!(operand.owner, owner);
            let value = operand.value.unwrap();
            assert!(all_values.contains(&value));
            assert!(module.value(value).unwrap().uses().contains(&id));
        }
    }
    assert_eq!(visited, slots.into_iter().collect());
    module.verify().unwrap();
    assert_eq!(llvm_print::print_module(&module).unwrap(), before);
}

#[test]
fn metadata_fields_keep_sparse_indices_and_mixed_ended_iterators_are_fused() {
    let mut module = llvm_parse::parse_module("@g = global i32 0\n!named = !{!0, !1}\n!0 = !{null, ptr @g, !\"text\", ptr @g, null}\n!1 = !DISubrange(upperBound: null, count: i64 7, lowerBound: 0, stride: i64 9)\n").unwrap();
    for (number, field_count) in [(0, 5), (1, 4)] {
        let node = module.metadata_reference(number);
        let owner = OperandOwner::Metadata(node);
        let slots: Vec<_> = module.owner_operands(owner).unwrap().collect();
        assert_eq!(
            slots
                .iter()
                .map(|&slot| module.operand(slot).unwrap().index)
                .collect::<Vec<_>>(),
            [1, 3]
        );
        let mut inputs = module.owner_operands(owner).unwrap();
        assert_eq!(inputs.size_hint(), (0, Some(field_count)));
        assert_eq!(inputs.next(), Some(slots[0]));
        assert_eq!(inputs.next_back(), Some(slots[1]));
        assert_eq!(inputs.next_back(), None);
        assert_eq!(inputs.next(), None);
        assert_eq!(inputs.next_back(), None);
        assert_eq!(inputs.size_hint(), (0, Some(0)));
    }
    let source = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&source).unwrap()).unwrap(),
        source
    );
}

#[test]
fn traversal_distinguishes_container_membership_from_operand_edges() {
    let module = llvm_parse::parse_module("@decl = external global i8\ndeclare void @g()\ndefine i32 @f(i32 %x) {\nentry:\n %v = add i32 %x, %x\n call void asm sideeffect \"\", \"\"()\n ret i32 %v\n}\n").unwrap();
    let (_, f) = module.functions().find(|(_, f)| !f.declaration).unwrap();
    let block = module.block(f.blocks()[0]).unwrap();
    for value in [f.value, f.arguments()[0], block.value] {
        assert_eq!(module.value_operands(value).unwrap().count(), 0);
    }
    assert!(module.value_operand_owner(f.value).unwrap().is_some());
    assert!(module.value_operand_owner(block.value).unwrap().is_none());
    for (value, data) in module
        .values()
        .filter(|(_, data)| matches!(data.kind, ValueKind::InlineAsm(_)))
    {
        assert!(module.value_operand_owner(value).unwrap().is_none());
        assert_eq!(module.value_operands(value).unwrap().count(), 0);
        assert_eq!(data.ty, Type::Pointer { address_space: 0 });
    }
    let result = module
        .instruction(block.instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let inputs = module.value_operands(result).unwrap().collect::<Vec<_>>();
    assert_eq!(inputs.len(), 2);
    assert_ne!(inputs[0], inputs[1]);
    assert_eq!(
        module.operand(inputs[0]).unwrap().value,
        module.operand(inputs[1]).unwrap().value
    );
    let void_call = block.instructions()[1];
    assert!(module.instruction(void_call).unwrap().result.is_none());
    assert_eq!(
        module
            .owner_operands(OperandOwner::Instruction(void_call))
            .unwrap()
            .count(),
        1
    );
    let (_, external) = module.globals().next().unwrap();
    assert_eq!(module.value_operands(external.value).unwrap().count(), 0);
}

#[test]
fn staged_links_and_retired_handles_are_visible_or_rejected_as_appropriate() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i32 %x) {\nentry:\n %dead = add i32 %x, %x\n ret i32 %x\n}\n",
    )
    .unwrap();
    let (_, f) = module.functions().next().unwrap();
    let dead = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let result = module.instruction(dead).unwrap().result.unwrap();
    let slots = module.value_operands(result).unwrap().collect::<Vec<_>>();
    let original_values: Vec<_> = module.values().map(|(id, _)| id).collect();
    let original_slots: Vec<_> = module.operands().map(|(id, _)| id).collect();
    module.clear_operand(slots[0]).unwrap();
    assert_eq!(module.operand(slots[0]).unwrap().value, None);
    assert_eq!(
        module.value_operands(result).unwrap().collect::<Vec<_>>(),
        slots
    );
    assert_eq!(
        module.operands().map(|(id, _)| id).collect::<Vec<_>>(),
        original_slots
    );
    module.erase_instruction(dead).unwrap();
    assert_eq!(
        module.values().map(|(id, _)| id).collect::<Vec<_>>(),
        original_values
            .into_iter()
            .filter(|&id| id != result)
            .collect::<Vec<_>>()
    );
    assert_eq!(
        module.operands().map(|(id, _)| id).collect::<Vec<_>>(),
        original_slots
            .into_iter()
            .filter(|id| !slots.contains(id))
            .collect::<Vec<_>>()
    );
    assert_eq!(
        module.value_operand_owner(result),
        Err(IrError::InvalidHandle)
    );
    assert!(matches!(
        module.value_operands(result),
        Err(IrError::InvalidHandle)
    ));
    assert!(matches!(
        module.owner_operands(OperandOwner::Instruction(dead)),
        Err(IrError::InvalidHandle)
    ));
    module.verify().unwrap();

    let undef = module.add_constant(Type::Integer(32)).unwrap();
    assert!(module.values().any(|(id, _)| id == undef));
    assert_eq!(module.value_operands(undef).unwrap().count(), 0);
    let forward = module.metadata_reference(999);
    assert!(matches!(
        module.owner_operands(OperandOwner::Metadata(forward)),
        Err(IrError::InvalidMetadata)
    ));
    let slot = module.add_metadata_value_operand(forward, 2).unwrap();
    assert_eq!(
        module
            .operands()
            .find(|(id, _)| *id == slot)
            .unwrap()
            .1
            .value,
        None
    );
    module
        .define_metadata(
            999,
            false,
            MetadataNodeData::Tuple {
                bare: false,
                operands: vec![
                    MetadataValue::Null,
                    MetadataValue::String(b"x".to_vec()),
                    MetadataValue::TypedValue {
                        ty: Type::Integer(32),
                        operand: slot,
                    },
                ],
            },
        )
        .unwrap();
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(forward))
            .unwrap()
            .collect::<Vec<_>>(),
        [slot]
    );
    module.set_operand(slot, undef).unwrap();
    module.verify().unwrap();
    assert!(module.value(undef).unwrap().uses().contains(&slot));
    assert!(matches!(
        module.owner_operands(OperandOwner::Constant(result)),
        Err(IrError::InvalidHandle)
    ));
}

#[test]
fn snapshotting_context_values_supports_a_native_constant_transformation() {
    let mut module = llvm_parse::parse_module("@g = global i32 0\n").unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let four = module.add_integer_constant(Type::Integer(32), 4).unwrap();
    let sum = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Add,
            Default::default(),
            [two, three],
        )
        .unwrap();
    let product = module
        .add_binary_constant(
            Type::Integer(32),
            Opcode::Mul,
            Default::default(),
            [sum, four],
        )
        .unwrap();
    let slot = module.globals().next().unwrap().1.initializer.unwrap();
    module.set_operand(slot, product).unwrap();
    let roots: Vec<_> = module
        .values()
        .filter(|(_, value)| value.kind == ValueKind::Constant && value.ty == Type::Integer(32))
        .map(|(id, _)| id)
        .collect();
    let mut changed = 0;
    for value in roots {
        let folded = module.materialize_scalar_constant(value).unwrap();
        if folded != value {
            module.replace_all_uses(value, folded).unwrap();
            changed += 1;
        }
    }
    assert_eq!(changed, 2);
    assert!(module.values().any(|(id, _)| id == sum));
    assert!(module.values().any(|(id, _)| id == product));
    assert!(matches!(
        module.value(sum).unwrap().constant,
        Some(Constant::Binary { .. })
    ));
    module.verify().unwrap();
    assert_eq!(
        llvm_print::print_module(&module).unwrap(),
        "@g = global i32 20\n"
    );
}

#[test]
fn owner_and_value_queries_check_module_identity_and_constant_tags() {
    let mut module = llvm_parse::parse_module(SOURCE).unwrap();
    let mut other = llvm_parse::parse_module(SOURCE).unwrap();
    let value = other.values().next().unwrap().0;
    assert_eq!(
        module.value_operand_owner(value),
        Err(IrError::ForeignHandle)
    );
    assert!(matches!(
        module.value_operands(value),
        Err(IrError::ForeignHandle)
    ));
    let mut owners: HashSet<_> = other.operands().map(|(_, operand)| operand.owner).collect();
    owners.insert(OperandOwner::Metadata(other.metadata_reference(0)));
    for owner in owners {
        assert!(
            matches!(module.owner_operands(owner), Err(IrError::ForeignHandle)),
            "{owner:?}"
        );
    }
    let global = module.globals().next().unwrap().1.value;
    assert!(matches!(
        module.owner_operands(OperandOwner::Constant(global)),
        Err(IrError::InvalidConstant)
    ));
    let literal = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let mut empty = module.value_operands(literal).unwrap();
    assert_eq!(empty.next(), None);
    assert_eq!(empty.next_back(), None);
}

#[test]
fn owner_input_order_follows_roles_after_call_growth_instead_of_arena_slots() {
    let mut module = llvm_parse::parse_module("declare void @callee(...)\ndefine void @f(i32 %x) {\nentry:\n call void (...) @callee() [\"deopt\"(i32 %x)]\n ret void\n}\n").unwrap();
    let (_, f) = module.functions().find(|(_, f)| !f.declaration).unwrap();
    let x = f.arguments()[0];
    let call = module.block(f.blocks()[0]).unwrap().instructions()[0];
    let instruction = module.instruction(call).unwrap();
    let old = instruction.operands().to_vec();
    let callee = module.operand(old[0]).unwrap().value.unwrap();
    let mut properties = instruction.call_properties().unwrap().clone();
    properties.argument_types = vec![Type::Integer(32)];
    properties.argument_attributes = vec![vec![]];
    module
        .set_call_properties_and_operands(call, properties, &[callee, x, x])
        .unwrap();
    let owner = OperandOwner::Instruction(call);
    let inputs = module.owner_operands(owner).unwrap().collect::<Vec<_>>();
    assert_eq!(inputs, module.instruction(call).unwrap().operands());
    assert_eq!(inputs[0], old[0]);
    assert_eq!(inputs[2], old[1]);
    let arena = module
        .operands()
        .filter(|(_, slot)| slot.owner == owner)
        .map(|(id, _)| id)
        .collect::<Vec<_>>();
    assert_eq!(arena, [inputs[0], inputs[2], inputs[1]]);
    module.verify().unwrap();
    let source = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&source).unwrap()).unwrap(),
        source
    );
}
