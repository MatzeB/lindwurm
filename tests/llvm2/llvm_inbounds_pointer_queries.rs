use llparse::{llvm_ir::*, llvm_parse, llvm_print};

const SOURCE: &str = "@data = global i8 0\n@alias = alias i8, ptr @data\ndeclare ptr @id(ptr returned)\ndefine ptr @f(ptr %p, i64 %i) {\nentry:\n %zero = getelementptr i8, ptr %p, i64 0\n %constant = getelementptr inbounds i8, ptr %p, i64 -1\n %dynamic = getelementptr inbounds i8, ptr %constant, i64 %i\n %undef = getelementptr inbounds i8, ptr %p, i64 undef\n %poison = getelementptr inbounds i8, ptr %p, i64 poison\n %stop = getelementptr i8, ptr %dynamic, i64 0\n %outer = getelementptr inbounds i8, ptr %zero, i64 4\n %returned = call ptr @id(ptr %dynamic)\n %as = addrspacecast ptr %returned to ptr addrspace(1)\n %back = addrspacecast ptr addrspace(1) %as to ptr\n %alias_offset = getelementptr inbounds i8, ptr @alias, i64 1\n %freeze = freeze ptr %dynamic\n ret ptr %back\n}\n";

fn named(module: &Module, name: &str) -> ValueId {
    module
        .values()
        .find(|(id, _)| module.name_str(*id).unwrap() == Some(name))
        .unwrap()
        .0
}

fn properties(inbounds: bool) -> GepProperties {
    GepProperties {
        source_element_type: Type::Integer(8),
        inbounds,
        nusw: false,
        nuw: false,
        inrange: None,
        ptr_add: false,
    }
}

#[test]
fn inbounds_modes_keep_non_inbounds_zero_geps_and_distinguish_dynamic_indices() {
    let module = llvm_parse::parse_module(SOURCE).unwrap();
    let snapshot = format!("{module:?}");
    for (name, any, constant) in [
        ("zero", "zero", "zero"),
        ("constant", "p", "p"),
        ("dynamic", "p", "dynamic"),
        ("undef", "p", "undef"),
        ("poison", "p", "poison"),
        ("stop", "stop", "stop"),
        ("outer", "zero", "zero"),
        ("returned", "p", "dynamic"),
        ("as", "p", "dynamic"),
        ("back", "p", "dynamic"),
        ("alias_offset", "alias", "alias"),
        ("freeze", "freeze", "freeze"),
        ("i", "i", "i"),
    ] {
        assert_eq!(
            module.strip_inbounds_offsets(named(&module, name)),
            Ok(named(&module, any)),
            "{name}"
        );
        assert_eq!(
            module.strip_inbounds_constant_offsets(named(&module, name)),
            Ok(named(&module, constant)),
            "{name}"
        );
    }
    assert_eq!(
        module.strip_pointer_casts(named(&module, "zero")),
        Ok(named(&module, "p"))
    );
    assert_eq!(format!("{module:?}"), snapshot);
    let text = llvm_print::print_module(&module).unwrap();
    assert_eq!(
        llvm_print::print_module(&llvm_parse::parse_module(&text).unwrap()).unwrap(),
        text
    );
}

#[test]
fn native_constants_and_folded_indices_share_the_walk_without_publication() {
    let mut module = Module::new();
    let global = module
        .add_global_declaration("g", Type::Integer(8), false)
        .unwrap();
    let base = module.global(global).unwrap().value;
    let ptr = Type::Pointer { address_space: 0 };
    let one = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    let two = module.add_integer_constant(Type::Integer(64), 2).unwrap();
    let folded = module
        .add_binary_constant(
            Type::Integer(64),
            Opcode::Add,
            IntegerFlags::default(),
            [one, two],
        )
        .unwrap();
    let gep = module
        .add_gep_constant(ptr.clone(), properties(true), vec![base, folded])
        .unwrap();
    let unbounded = module
        .add_gep_constant(ptr.clone(), properties(false), vec![gep, one])
        .unwrap();
    let cast = module
        .add_cast_constant(
            Type::Pointer { address_space: 1 },
            Opcode::AddrSpaceCast,
            gep,
        )
        .unwrap();
    let poison = module
        .add_constant_value(Type::Integer(64), Constant::Poison)
        .unwrap();
    let poisoned = module
        .add_gep_constant(ptr, properties(true), vec![base, poison])
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.strip_inbounds_offsets(gep), Ok(base));
    assert_eq!(module.strip_inbounds_constant_offsets(gep), Ok(base));
    assert_eq!(module.strip_inbounds_offsets(unbounded), Ok(unbounded));
    assert_eq!(module.strip_inbounds_constant_offsets(cast), Ok(base));
    assert_eq!(module.strip_inbounds_offsets(poisoned), Ok(base));
    assert_eq!(
        module.strip_inbounds_constant_offsets(poisoned),
        Ok(poisoned)
    );
    assert_eq!(format!("{module:?}"), before);
    module.verify().unwrap();
}

#[test]
fn staged_links_cycles_and_native_edits_are_observed_without_mutation() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let ptr = Type::Pointer { address_space: 0 };
    let p = module.add_argument(f, ptr.clone(), None).unwrap();
    let block = module.append_block(f, None).unwrap();
    let gep = module
        .append_instruction(block, Opcode::GetElementPtr, Some((ptr, None)), 2)
        .unwrap();
    let value = module.instruction(gep).unwrap().result.unwrap();
    assert_eq!(
        module.strip_inbounds_offsets(value),
        Err(IrError::BrokenLink)
    );
    module.set_gep_properties(gep, properties(true)).unwrap();
    let slots = module.instruction(gep).unwrap().operands().to_vec();
    module.set_operand(slots[0], p).unwrap();
    assert_eq!(module.strip_inbounds_offsets(value), Ok(p));
    assert_eq!(
        module.strip_inbounds_constant_offsets(value),
        Err(IrError::BrokenLink)
    );
    let index = module.add_integer_constant(Type::Integer(64), 1).unwrap();
    module.set_operand(slots[1], index).unwrap();
    assert_eq!(module.strip_inbounds_constant_offsets(value), Ok(p));
    module.set_gep_properties(gep, properties(false)).unwrap();
    assert_eq!(module.strip_inbounds_offsets(value), Ok(value));
    module.set_gep_properties(gep, properties(true)).unwrap();
    module.set_operand(slots[0], value).unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.strip_inbounds_offsets(value), Ok(value));
    assert_eq!(module.strip_inbounds_constant_offsets(value), Ok(value));
    assert_eq!(format!("{module:?}"), before);
    let mut other = Module::new();
    let foreign = other
        .add_constant_value(Type::Pointer { address_space: 0 }, Constant::Null)
        .unwrap();
    assert_eq!(
        module.strip_inbounds_offsets(foreign),
        Err(IrError::ForeignHandle)
    );
}
