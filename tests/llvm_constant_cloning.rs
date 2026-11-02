use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn inputs(module: &Module, value: ValueId) -> Vec<ValueId> {
    module
        .value(value)
        .unwrap()
        .constant
        .as_ref()
        .unwrap()
        .operands()
        .iter()
        .map(|&slot| module.operand(slot).unwrap().value.unwrap())
        .collect()
}

fn stable(module: &Module) {
    module.verify().unwrap();
    let text = llvm_print::print_module(module).unwrap();
    let reparsed = llvm_parse::parse_module(&text).unwrap();
    reparsed.verify().unwrap();
    assert_eq!(text, llvm_print::print_module(&reparsed).unwrap());
}

#[test]
fn nested_blockaddresses_retarget_functions_and_blocks_without_touching_sources() {
    let mut m = Module::new();
    let mut functions = vec![];
    for name in ["f", "g"] {
        let f = m.add_function(name);
        let entry = m.append_block(f, None).unwrap();
        let target = m.append_block(f, None).unwrap();
        for block in [entry, target] {
            m.append_instruction_with_operands(
                block,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[],
            )
            .unwrap();
        }
        functions.push((f, target));
    }
    let (f, source) = functions[0];
    let (g, dest) = functions[1];
    let address = m.add_block_address_constant(f, source).unwrap();
    let cast = m
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, address)
        .unwrap();
    let ty = Type::Array {
        count: 2,
        element: Box::new(Type::Integer(64)),
    };
    let root = m.add_aggregate_constant(ty, vec![cast, cast]).unwrap();
    let map = [
        (m.function(f).unwrap().value, m.function(g).unwrap().value),
        (m.block(source).unwrap().value, m.block(dest).unwrap().value),
    ];
    let copied = m
        .clone_constants_with_values(&[root, cast, root], &map)
        .unwrap();
    assert_eq!(copied[0], copied[2]);
    assert_eq!(inputs(&m, copied[0]), vec![copied[1], copied[1]]);
    let new_address = inputs(&m, copied[1])[0];
    assert_eq!(inputs(&m, new_address), vec![map[0].1, map[1].1]);
    assert_eq!(inputs(&m, root), vec![cast, cast]);
    assert_eq!(inputs(&m, address), vec![map[0].0, map[1].0]);
    // Repeated remapping finds the same interned expressions.
    let before = format!("{m:?}");
    assert_eq!(
        m.clone_constants_with_values(&[root, cast, root], &map)
            .unwrap(),
        copied
    );
    assert_eq!(format!("{m:?}"), before);
    // Retargeting just the block cannot leave the old function operand behind.
    assert_eq!(
        m.clone_constants_with_values(&[root], &[map[1]]),
        Err(IrError::InvalidBlockAddress)
    );
    assert_eq!(format!("{m:?}"), before);
    for (name, value) in [("original", root), ("copied", copied[0])] {
        let global = m
            .add_global_definition(name, m.value(value).unwrap().ty.clone(), true)
            .unwrap();
        m.set_operand(m.global(global).unwrap().initializer.unwrap(), value)
            .unwrap();
    }
    let printed = llvm_print::print_module(&m).unwrap();
    assert!(printed.contains("blockaddress(@f,"));
    assert!(printed.contains("blockaddress(@g,"));
    stable(&m);
}

#[test]
fn substitutions_are_simultaneous_and_explicit_roots_stop_descent() {
    let mut m = Module::new();
    let ty = Type::Integer(32);
    let a = m.add_integer_constant(ty.clone(), 1).unwrap();
    let b = m.add_integer_constant(ty.clone(), 2).unwrap();
    let c = m.add_integer_constant(ty.clone(), 3).unwrap();
    let expression = m
        .add_binary_constant(ty.clone(), Opcode::Sub, IntegerFlags::default(), [a, b])
        .unwrap();
    let result = m
        .clone_constants_with_values(&[expression, a], &[(a, b), (b, c)])
        .unwrap();
    assert_eq!(inputs(&m, result[0]), vec![b, c]);
    assert_eq!(result[1], b);
    let swapped = m
        .clone_constants_with_values(&[expression], &[(a, b), (b, a)])
        .unwrap()[0];
    assert_eq!(inputs(&m, swapped), vec![b, a]);
    let before = format!("{m:?}");
    assert_eq!(
        m.clone_constants_with_values(&[expression], &[(expression, expression), (a, c)])
            .unwrap(),
        vec![expression]
    );
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(
        m.clone_constants_with_values(&[expression], &[(expression, a), (a, c)])
            .unwrap(),
        vec![a]
    );
    stable(&m);
}

#[test]
fn globals_are_leaves_and_unaffected_graphs_and_hints_are_exact_noops() {
    let mut m = llvm_parse::parse_module("@a = global i32 1\n@b = global i32 2\ndefine i32 @f(i32 %x) {\n %y = add i32 %x, %x\n ret i32 %y\n uselistorder i32 %x, {1, 0}\n}\n").unwrap();
    let globals: Vec<_> = m.globals().map(|(_, g)| g.value).collect();
    let one = m.add_integer_constant(Type::Integer(32), 1).unwrap();
    let two = m.add_integer_constant(Type::Integer(32), 2).unwrap();
    let before = format!("{m:?}");
    assert_eq!(
        m.clone_constants_with_values(&globals, &[(one, two)])
            .unwrap(),
        globals
    );
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(
        m.clone_constants_with_values(&[globals[0]], &[(globals[0], globals[1])])
            .unwrap(),
        vec![globals[1]]
    );
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(m.clone_constants_with_values(&[], &[]).unwrap(), vec![]);
    assert_eq!(format!("{m:?}"), before);
    stable(&m);
}

#[test]
fn late_invalid_gep_restores_new_constants_existing_uses_and_active_hints() {
    let mut m =
        llvm_parse::parse_module("define void @f(i32 %x) {\n %y = add i32 %x, %x\n ret void\n}\n")
            .unwrap();
    let ptr = Type::Pointer { address_space: 0 };
    let null = m.add_constant_value(ptr.clone(), Constant::Null).unwrap();
    let poison = m.add_constant_value(ptr.clone(), Constant::Poison).unwrap();
    let cast = m
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, null)
        .unwrap();
    // A rebuilt child can reuse a pre-existing node outside the source graph.
    let existing = m
        .add_cast_constant(Type::Integer(64), Opcode::PtrToInt, poison)
        .unwrap();
    let root = m
        .add_aggregate_constant(
            Type::Array {
                count: 2,
                element: Box::new(Type::Integer(64)),
            },
            vec![cast, cast],
        )
        .unwrap();
    let zero = m.add_integer_constant(Type::Integer(32), 0).unwrap();
    let one = m.add_integer_constant(Type::Integer(32), 1).unwrap();
    let bad = m.add_integer_constant(Type::Integer(32), 99).unwrap();
    let gep = m
        .add_gep_constant(
            ptr,
            GepProperties {
                source_element_type: Type::Struct {
                    packed: false,
                    fields: vec![Type::Integer(32), Type::Integer(32)],
                },
                inbounds: false,
                nusw: false,
                nuw: false,
                inrange: None,
                ptr_add: false,
            },
            vec![null, zero, one],
        )
        .unwrap();
    let (f, data) = m.functions().next().unwrap();
    let x = data.arguments()[0];
    let hint = m.reserve_use_list_order(Some(f), vec![1, 0]).unwrap();
    m.set_use_list_target(hint, UseListTarget::Value(x))
        .unwrap();
    assert!(m.use_list_order_is_active(hint).unwrap());
    let old_uses = m.value(existing).unwrap().uses().to_vec();
    let before = format!("{m:?}");
    assert!(
        m.clone_constants_with_values(&[root, gep], &[(null, poison), (one, bad)])
            .is_err()
    );
    assert_eq!(format!("{m:?}"), before);
    assert_eq!(m.value(existing).unwrap().uses(), old_uses);
    assert!(m.use_list_order_is_active(hint).unwrap());
    stable(&m);
}

#[test]
fn deep_shared_graphs_remap_iteratively_and_keep_original_links() {
    let mut m = Module::new();
    let ty = Type::Integer(64);
    let zero = m.add_integer_constant(ty.clone(), 0).unwrap();
    let one = m.add_integer_constant(ty.clone(), 1).unwrap();
    let two = m.add_integer_constant(ty.clone(), 2).unwrap();
    let mut source = one;
    let depth = 1024;
    let flags = IntegerFlags {
        nuw: true,
        ..IntegerFlags::default()
    };
    for _ in 0..depth {
        source = m
            .add_binary_constant(ty.clone(), Opcode::Add, flags, [source, zero])
            .unwrap();
    }
    let copy = m
        .clone_constants_with_values(&[source], &[(one, two)])
        .unwrap()[0];
    let (mut old, mut new) = (source, copy);
    for _ in 0..depth {
        assert_ne!(old, new);
        assert!(
            matches!(m.value(new).unwrap().constant.as_ref(), Some(Constant::Binary { flags: stored, .. }) if *stored == flags)
        );
        let before = inputs(&m, old);
        let after = inputs(&m, new);
        assert_eq!(before[1], zero);
        assert_eq!(after[1], zero);
        old = before[0];
        new = after[0];
    }
    assert_eq!((old, new), (one, two));
    m.verify_links().unwrap();
}

#[test]
fn invalid_maps_and_nonconstant_roots_are_readonly_errors() {
    let mut m = Module::new();
    let a = m.add_integer_constant(Type::Integer(32), 1).unwrap();
    let b = m.add_integer_constant(Type::Integer(32), 2).unwrap();
    let wrong = m.add_integer_constant(Type::Integer(64), 1).unwrap();
    let f = m.add_function("f");
    let arg = m.add_argument(f, Type::Integer(32), None).unwrap();
    let mut foreign = Module::new();
    let other = foreign.add_integer_constant(Type::Integer(32), 1).unwrap();
    let before = format!("{m:?}");
    for (roots, map) in [
        (vec![a], vec![(a, b), (a, a)]),
        (vec![], vec![(a, wrong)]),
        (vec![], vec![(a, other)]),
        (vec![arg], vec![]),
        (vec![a], vec![(a, arg)]),
        (vec![other], vec![]),
    ] {
        assert!(m.clone_constants_with_values(&roots, &map).is_err());
        assert_eq!(format!("{m:?}"), before);
    }
    assert_eq!(
        m.clone_constants_with_values(&[a], &[(a, b), (a, b)])
            .unwrap(),
        vec![b]
    );
    assert_eq!(format!("{m:?}"), before);
}
