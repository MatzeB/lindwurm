use llparse::llvm_ir::{
    Constant, IrError, Module, Opcode, OperandOwner, Type, UseListTarget, ValueId,
};
use llparse::{llvm_parse, llvm_print};

fn binary(module: &mut Module, opcode: Opcode, inputs: [ValueId; 2]) -> ValueId {
    let ty = module.value(inputs[0]).unwrap().ty.clone();
    module
        .add_binary_constant(ty, opcode, Default::default(), inputs)
        .unwrap()
}
fn pointer(module: &Module, name: &str) -> ValueId {
    module.named_global(name.as_bytes()).unwrap()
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
fn constant_batch_erasure_retires_exactly_selected_handles_slots_and_cache_entries() {
    let mut module = Module::new();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let sum = binary(&mut module, Opcode::Add, [two, three]);
    let top = binary(&mut module, Opcode::Mul, [sum, three]);
    let sum_slots = module.value_operands(sum).unwrap().collect::<Vec<_>>();
    let top_slots = module.value_operands(top).unwrap().collect::<Vec<_>>();
    assert_eq!(module.erase_constant(sum), Err(IrError::LiveUses));
    assert_eq!(module.erase_constants(&[sum, top, sum]), Ok(2));
    for id in [sum, top] {
        assert!(matches!(module.value(id), Err(IrError::InvalidHandle)));
        assert!(!module.values().any(|(value, _)| value == id));
    }
    for slot in sum_slots.into_iter().chain(top_slots) {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
        assert!(!module.operands().any(|(id, _)| id == slot));
    }
    assert!(module.value(two).unwrap().uses().is_empty());
    assert!(module.value(three).unwrap().uses().is_empty());
    let replacement = binary(&mut module, Opcode::Add, [two, three]);
    assert_ne!(replacement, sum);
    module.erase_constant(replacement).unwrap();
    module.erase_constant(two).unwrap();
    let recreated = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    assert_ne!(recreated, two);
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 2).unwrap(),
        recreated
    );
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 3).unwrap(),
        three
    );
    module.verify().unwrap();
}

#[test]
fn literal_families_and_empty_composites_can_be_explicitly_retired_and_reinterned() {
    for (ty, spelling) in [
        (Type::Integer(1), "true"),
        (Type::Float, "-0.0"),
        (Type::Pointer { address_space: 3 }, "null"),
        (Type::Integer(64), "undef"),
        (Type::Integer(64), "poison"),
        (Type::Token, "none"),
        (
            Type::Array {
                count: 3,
                element: Box::new(Type::Integer(8)),
            },
            "c\"abc\"",
        ),
        (
            Type::Vector {
                count: 2,
                scalable: false,
                element: Box::new(Type::Integer(32)),
            },
            "zeroinitializer",
        ),
    ] {
        let mut module = Module::new();
        let old = llvm_parse::add_literal_constant(&mut module, ty.clone(), spelling).unwrap();
        let constant = module.value(old).unwrap().constant.clone();
        module.erase_constant(old).unwrap();
        let new = llvm_parse::add_literal_constant(&mut module, ty.clone(), spelling).unwrap();
        assert_ne!(old, new);
        assert_eq!(module.value(new).unwrap().constant, constant);
        assert_eq!(
            llvm_parse::add_literal_constant(&mut module, ty, spelling).unwrap(),
            new
        );
        module.verify().unwrap();
    }
    let mut module = Module::new();
    let ty = Type::Struct {
        fields: vec![],
        packed: false,
    };
    let old = module.add_aggregate_constant(ty.clone(), vec![]).unwrap();
    module.erase_constant(old).unwrap();
    let new = module.add_aggregate_constant(ty, vec![]).unwrap();
    assert_ne!(new, old);
    module.verify().unwrap();
}

#[test]
fn failures_and_noops_preserve_arenas_links_cache_identity_names_and_use_hints() {
    let mut module = llvm_parse::parse_module("@g = global i32 2\ndefine void @f(i32 %x) {\nentry:\n %unused = add i32 %x, %x\n ret void\n}\n").unwrap();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let sum = binary(&mut module, Opcode::Add, [two, three]);
    let (function, data) = module.functions().next().unwrap();
    let x = data.arguments()[0];
    let hint = module
        .reserve_use_list_order(Some(function), vec![1, 0])
        .unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    let values: Vec<_> = module
        .values()
        .map(|(id, value)| {
            (
                id,
                value.ty.clone(),
                value.kind,
                value.constant.clone(),
                value.uses().to_vec(),
            )
        })
        .collect();
    let operands: Vec<_> = module
        .operands()
        .map(|(id, operand)| (id, *operand))
        .collect();
    let before = stable(&module);
    let global = module.globals().next().unwrap().1.value;
    let mut foreign = Module::new();
    let other = foreign.add_integer_constant(Type::Integer(32), 7).unwrap();
    for (selection, expected) in [
        (vec![sum, two], IrError::LiveUses),
        (vec![sum, other], IrError::ForeignHandle),
        (vec![sum, global], IrError::InvalidConstant),
        (vec![sum, x], IrError::InvalidConstant),
    ] {
        assert_eq!(module.erase_constants(&selection), Err(expected));
        assert_eq!(
            module
                .values()
                .map(|(id, value)| (
                    id,
                    value.ty.clone(),
                    value.kind,
                    value.constant.clone(),
                    value.uses().to_vec()
                ))
                .collect::<Vec<_>>(),
            values
        );
        assert_eq!(
            module
                .operands()
                .map(|(id, operand)| (id, *operand))
                .collect::<Vec<_>>(),
            operands
        );
        assert!(module.use_list_order_is_active(hint).unwrap());
        assert_eq!(stable(&module), before);
        assert_eq!(
            module.add_integer_constant(Type::Integer(32), 2).unwrap(),
            two
        );
    }
    assert_eq!(module.erase_constants(&[]), Ok(0));
    assert_eq!(module.remove_dead_constant_users(x), Ok(0));
    assert_eq!(
        module.remove_dead_constant_users(other),
        Err(IrError::ForeignHandle)
    );
    assert!(module.use_list_order_is_active(hint).unwrap());
    module.erase_constant(sum).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.erase_constant(sum), Err(IrError::InvalidHandle));
    assert_eq!(
        module.remove_dead_constant_users(sum),
        Err(IrError::InvalidHandle)
    );
    module.verify().unwrap();
}

#[test]
fn dead_user_cleanup_keeps_shared_live_dependencies_and_the_queried_root() {
    let mut module =
        llvm_parse::parse_module("@root = external global i8\n@pin = global i64 0\n").unwrap();
    let root = pointer(&module, "root");
    let cast = module
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, root)
        .unwrap();
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let dead = binary(&mut module, Opcode::Add, [cast, one]);
    let live = binary(&mut module, Opcode::Sub, [cast, one]);
    let slot = module.globals().nth(1).unwrap().1.initializer.unwrap();
    module.set_operand(slot, live).unwrap();
    assert_eq!(module.remove_dead_constant_users(root), Ok(1));
    assert!(matches!(module.value(dead), Err(IrError::InvalidHandle)));
    assert!(module.value(cast).is_ok());
    assert!(module.value(live).is_ok());
    let text = stable(&module);
    assert!(text.contains("sub (i64 ptrtoint (ptr @root to i64), i64 1)"));
    assert_eq!(module.remove_dead_constant_users(root), Ok(0));
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    module.set_operand(slot, zero).unwrap();
    assert_eq!(module.remove_dead_constant_users(root), Ok(2));
    assert!(module.value(root).unwrap().uses().is_empty());
    assert!(module.value(one).is_ok());
    assert!(module.value(zero).is_ok());
    assert_eq!(module.remove_dead_constant_users(one), Ok(0));
    stable(&module);
}

#[test]
fn metadata_and_debug_wrapper_links_pin_constants_until_explicitly_repaired() {
    let mut module = llvm_parse::parse_module(
        "@root = external global i8\n!0 = !{i64 ptrtoint (ptr @root to i64)}\n",
    )
    .unwrap();
    let root = pointer(&module, "root");
    let node = module.metadata_reference(0);
    let slot = module
        .owner_operands(OperandOwner::Metadata(node))
        .unwrap()
        .next()
        .unwrap();
    let cast = module.operand(slot).unwrap().value.unwrap();
    let wrapper = module.add_value_as_metadata(cast).unwrap();
    assert_eq!(module.erase_constant(cast), Err(IrError::LiveUses));
    assert_eq!(module.remove_dead_constant_users(root), Ok(0));
    let zero = module.add_integer_constant(Type::Integer(64), 0).unwrap();
    module.set_operand(slot, zero).unwrap();
    assert_eq!(module.remove_dead_constant_users(root), Ok(0));
    module.erase_metadata_as_value(wrapper).unwrap();
    assert_eq!(module.remove_dead_constant_users(root), Ok(1));
    assert_eq!(
        stable(&module),
        "@root = external global i8\n!0 = !{i64 0}\n"
    );
}

#[test]
fn removing_dead_blockaddresses_enables_checked_block_deletion() {
    let mut module = llvm_parse::parse_module(
        "@slot = global ptr null\ndefine void @f() {\nentry:\n ret void\ndead:\n ret void\n}\n",
    )
    .unwrap();
    let (function, data) = module.functions().next().unwrap();
    let dead = data.blocks()[1];
    let label = module.block(dead).unwrap().value;
    let address = module.add_block_address_constant(function, dead).unwrap();
    let cast = module
        .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, address)
        .unwrap();
    let slot = module.globals().next().unwrap().1.initializer.unwrap();
    module.set_operand(slot, cast).unwrap();
    assert_eq!(module.remove_dead_constant_users(label), Ok(0));
    assert_eq!(module.erase_block(dead), Err(IrError::LiveUses));
    let null = module
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    module.set_operand(slot, null).unwrap();
    // Losing the printed user alone does not disconnect context-owned constants.
    assert_eq!(module.erase_block(dead), Err(IrError::LiveUses));
    assert_eq!(module.remove_dead_constant_users(label), Ok(2));
    module.erase_block(dead).unwrap();
    assert_eq!(module.function(function).unwrap().blocks().len(), 1);
    assert!(matches!(module.value(address), Err(IrError::InvalidHandle)));
    assert!(matches!(module.value(cast), Err(IrError::InvalidHandle)));
    assert!(matches!(module.value(label), Err(IrError::InvalidHandle)));
    stable(&module);
}

#[test]
fn large_repeated_inputs_keep_surviving_use_order_and_deep_cleanup_is_iterative() {
    let mut module = llvm_parse::parse_module("@pin = global i32 0\n").unwrap();
    let zero = module.add_integer_constant(Type::Integer(32), 0).unwrap();
    let before = module.value(zero).unwrap().uses().to_vec();
    let array = module
        .add_aggregate_constant(
            Type::Array {
                count: 1024,
                element: Box::new(Type::Integer(32)),
            },
            vec![zero; 1024],
        )
        .unwrap();
    module.erase_constant(array).unwrap();
    assert_eq!(module.value(zero).unwrap().uses(), before);
    module.verify().unwrap();
    let mut module = llvm_parse::parse_module("@root = external global i8\n").unwrap();
    let root = pointer(&module, "root");
    let mut next = root;
    for _ in 0..512 {
        next = module
            .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, next)
            .unwrap();
    }
    assert_eq!(module.remove_dead_constant_users(root), Ok(512));
    assert!(module.value(root).unwrap().uses().is_empty());
    assert!(matches!(module.value(next), Err(IrError::InvalidHandle)));
    module.verify().unwrap();
}

#[test]
fn teardown_accepts_unfilled_inputs_and_invalidates_hints_targeting_erased_values() {
    let mut module = Module::new();
    let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
    let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
    let sum = binary(&mut module, Opcode::Add, [two, three]);
    let slots = module.value_operands(sum).unwrap().collect::<Vec<_>>();
    module.clear_operand(slots[0]).unwrap();
    let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
    module
        .set_use_list_target(hint, UseListTarget::Value(sum))
        .unwrap();
    module.erase_constant(sum).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert!(module.value(two).unwrap().uses().is_empty());
    assert!(module.value(three).unwrap().uses().is_empty());
    assert!(matches!(
        module.value(two).unwrap().constant,
        Some(Constant::Integer(_))
    ));
    module.verify().unwrap();
}

#[test]
fn alias_binding_duplicates_survive_cache_representative_and_non_representative_erasure() {
    let mut module = Module::new();
    let a = module
        .add_constant_value(Type::Named("A".into()), Constant::Undef)
        .unwrap();
    let b = module
        .add_constant_value(Type::Named("B".into()), Constant::Undef)
        .unwrap();
    let c = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    module
        .add_type_definition("A", Some(Type::Integer(32)))
        .unwrap();
    module
        .add_type_definition("B", Some(Type::Integer(32)))
        .unwrap();
    module.bind_type_names().unwrap();
    for value in [a, b, c] {
        assert_eq!(module.value(value).unwrap().ty, Type::Integer(32));
        assert_eq!(module.value(value).unwrap().constant, Some(Constant::Undef));
    }
    let canonical = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    let survivors: Vec<_> = [a, b, c]
        .into_iter()
        .filter(|&id| id != canonical)
        .collect();
    module.erase_constant(canonical).unwrap();
    let replacement = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    assert_eq!(replacement, survivors[0]);
    module.erase_constant(survivors[1]).unwrap();
    assert_eq!(
        module
            .add_constant_value(Type::Integer(32), Constant::Undef)
            .unwrap(),
        replacement
    );
    module.erase_constant(replacement).unwrap();
    let recreated = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    assert!(![a, b, c].contains(&recreated));
    module.verify().unwrap();
}
