// Some tests here pass handles of another module, which only debug builds detect.
#![cfg_attr(not(debug_assertions), allow(unused_imports))]
use llparse::llvm_ir::TypeRef;
use llparse::llvm_ir::{
    Constant, FunctionId, GlobalId, GlobalProperties, IndirectSymbolKind, IndirectSymbolProperties,
    IrError, Module, OperandOwner, Type, ValueId, ValueKind,
};
use llparse::{llvm_parse, llvm_print};

fn global(module: &Module, name: &str) -> GlobalId {
    module
        .globals()
        .find(|(_, g)| module.name_str(g.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
}
fn symbol(module: &Module, name: &str) -> ValueId {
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
fn mixed_function_variable_alias_and_ifunc_sets_retire_with_stable_survivors() {
    let mut module = llvm_parse::parse_module("@cell = global ptr @entry\n@alias = alias void (), ptr @entry\n@dynamic = ifunc void (), ptr @resolve\n@keep = global i32 7\ndeclare void @external()\ndefine void @entry() {\nentry:\n %p = load ptr, ptr @cell\n call void @alias()\n call void @external()\n ret void\n}\ndefine ptr @resolve() {\nentry:\n ret ptr @entry\n}\ndefine void @survivor() {\nentry:\n call void @external()\n ret void\n}\n").unwrap();
    let names = ["cell", "alias", "dynamic", "entry", "resolve"];
    let values: Vec<_> = names.iter().map(|name| symbol(&module, name)).collect();
    let cell = global(&module, "cell");
    let aliases: Vec<_> = module.indirect_symbols().map(|(id, _)| id).collect();
    let functions = [function(&module, "entry"), function(&module, "resolve")];
    let external = symbol(&module, "external");
    let keep = global(&module, "keep");
    let survivor = function(&module, "survivor");
    let block = module.function(survivor).unwrap().blocks()[0];
    let call = module.block(block).unwrap().instructions()[0];
    let retained_use = module.instruction(call).unwrap().operands()[0];
    let before = stable(&module);
    assert_eq!(module.erase_functions(&functions), Err(IrError::LiveUses));
    assert_eq!(stable(&module), before);
    let mut duplicate = values.clone();
    duplicate.push(values[0]);
    assert_eq!(module.erase_global_values(&duplicate), Ok(5));
    for &value in &values {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    assert!(module.global(cell).is_err());
    for id in aliases {
        assert!(module.indirect_symbol(id).is_err());
    }
    for id in functions {
        assert!(module.function(id).is_err());
    }
    assert_eq!(module.value(external).unwrap().uses(), &[retained_use]);
    assert_eq!(
        module.globals().map(|(id, _)| id).collect::<Vec<_>>(),
        [keep]
    );
    assert!(stable(&module).contains("@survivor"));
    for name in names {
        assert_eq!(module.named_global(name.as_bytes()), None);
    }
    let fresh = module
        .add_global_declaration("cell", Type::Integer(32), false)
        .unwrap();
    assert_ne!(fresh, cell);
    assert_ne!(module.global(fresh).unwrap().value, values[0]);
    stable(&module);
}

#[test]
fn native_mutual_initializers_retire_dependent_constants_and_wrappers() {
    let mut module = Module::new();
    let ptr = TypeRef::PTR;
    let a = module.add_global_definition("a", ptr, false).unwrap();
    let b = module.add_global_definition("b", ptr, false).unwrap();
    let av = module.global(a).unwrap().value;
    let bv = module.global(b).unwrap().value;
    let ai = module.global(a).unwrap().initializer.unwrap();
    let bi = module.global(b).unwrap().initializer.unwrap();
    module.set_operand(ai, bv).unwrap();
    module.set_operand(bi, av).unwrap();
    let cast = module
        .add_cast_constant(Type::Integer(64), llparse::llvm_ir::Opcode::PtrToInt, av)
        .unwrap();
    let wrapper = module.add_value_as_metadata(cast).unwrap();
    let wrapped = module.metadata_as_value(wrapper).unwrap().value;
    let literal = module.add_integer_constant(Type::Integer(32), 7).unwrap();
    stable(&module);
    assert_eq!(module.erase_global(a), Err(IrError::LiveUses));
    assert_eq!(module.erase_globals(&[b, a, a]), Ok(2));
    for value in [av, bv, cast, wrapped] {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    assert!(module.metadata_as_value(wrapper).is_err());
    assert!(module.operand(ai).is_err());
    assert!(module.operand(bi).is_err());
    assert!(module.value(literal).is_ok());
    assert_eq!(
        module.add_integer_constant(Type::Integer(32), 7).unwrap(),
        literal
    );
    assert!(module.globals().next().is_none());
    stable(&module);
}

#[test]
fn outside_users_pin_the_entire_selection_without_changing_links_or_names() {
    for extra in [
        "@outside = global ptr @a\n",
        "!0 = !{ptr @a}\n",
        "define ptr @outside() {\nentry:\n ret ptr @a\n}\n",
        "declare void @llvm.test.consume(metadata)\ndefine void @outside() {\nentry:\n call void @llvm.test.consume(metadata ptr @a)\n ret void\n}\n",
    ] {
        let mut module = llvm_parse::parse_module(format!(
            "@first = global i32 9\n@a = global ptr @b\n@b = global ptr @a\n{extra}"
        ))
        .unwrap();
        let values: Vec<_> = ["first", "a", "b"]
            .iter()
            .map(|name| symbol(&module, name))
            .collect();
        let uses: Vec<_> = values
            .iter()
            .map(|&v| module.value(v).unwrap().uses().to_vec())
            .collect();
        let items = module.items().to_vec();
        let before = stable(&module);
        assert_eq!(module.erase_global_values(&values), Err(IrError::LiveUses));
        assert_eq!(module.items(), items);
        assert_eq!(stable(&module), before);
        for (&value, uses) in values.iter().zip(&uses) {
            assert_eq!(module.value(value).unwrap().uses(), uses);
        }
    }
}

#[test]
fn erasing_aliases_and_ifuncs_unlinks_targets_and_preserves_their_definitions() {
    let mut module = llvm_parse::parse_module("@data = global i32 1\n@a = alias i32, ptr @data\n@b = alias i32, ptr @a\n@dynamic = ifunc void (), ptr @resolve\ndefine ptr @resolve() {\nentry:\n ret ptr @target\n}\ndefine void @target() {\nentry:\n ret void\n}\n").unwrap();
    let ids: Vec<_> = module.indirect_symbols().map(|(id, _)| id).collect();
    let slots: Vec<_> = ids
        .iter()
        .map(|&id| module.indirect_symbol(id).unwrap().target)
        .collect();
    let data = symbol(&module, "data");
    let resolver = symbol(&module, "resolve");
    let before = stable(&module);
    assert_eq!(module.erase_indirect_symbol(ids[0]), Err(IrError::LiveUses));
    assert_eq!(stable(&module), before);
    assert_eq!(
        module.erase_indirect_symbols(&[ids[2], ids[1], ids[0], ids[2]]),
        Ok(3)
    );
    assert!(module.value(data).unwrap().uses().is_empty());
    assert!(module.value(resolver).unwrap().uses().is_empty());
    for slot in slots {
        assert!(module.operand(slot).is_err());
    }
    assert_eq!(module.functions().count(), 2);
    assert_eq!(module.globals().count(), 1);
    assert_eq!(module.indirect_symbols().count(), 0);
    let fresh = module
        .add_indirect_symbol(
            "a",
            IndirectSymbolKind::Alias,
            Type::Integer(32),
            Type::Pointer { address_space: 0 },
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    assert_ne!(fresh, ids[0]);
    module
        .set_operand(module.indirect_symbol(fresh).unwrap().target, data)
        .unwrap();
    stable(&module);
}

#[cfg(debug_assertions)]
#[test]
fn staged_foreign_stale_wrong_kind_and_empty_selections_have_checked_semantics() {
    let mut module = Module::new();
    let g = module
        .add_global_definition("g", Type::Integer(32), false)
        .unwrap();
    let gv = module.global(g).unwrap().value;
    let mut foreign = Module::new();
    let other = foreign
        .add_global_declaration("other", Type::Integer(32), false)
        .unwrap();
    assert_eq!(module.erase_global_values(&[]), Ok(0));
    assert_eq!(
        module.erase_globals(&[g, other]),
        Err(IrError::ForeignHandle)
    );
    let constant = module.add_integer_constant(Type::Integer(32), 1).unwrap();
    assert_eq!(
        module.erase_global_values(&[gv, constant]),
        Err(IrError::InvalidGlobalValue)
    );
    assert!(module.global(g).is_ok());
    let ptr = TypeRef::PTR;
    let alias = module
        .add_indirect_symbol(
            "a",
            IndirectSymbolKind::Alias,
            Type::Integer(32),
            ptr,
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let ifunc = module
        .add_indirect_symbol(
            "i",
            IndirectSymbolKind::IFunc,
            Type::Function {
                result: TypeRef::VOID,
                parameters: vec![],
                variadic: false,
            },
            ptr,
            IndirectSymbolProperties::default(),
        )
        .unwrap();
    let targets = [
        module.indirect_symbol(alias).unwrap().target,
        module.indirect_symbol(ifunc).unwrap().target,
    ];
    module.erase_global(g).unwrap();
    assert_eq!(module.erase_global(g), Err(IrError::InvalidHandle));
    assert_eq!(
        module.erase_global_values(&[gv]),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(module.erase_indirect_symbols(&[alias, ifunc]), Ok(2));
    for slot in targets {
        assert!(module.operand(slot).is_err());
    }
    assert_eq!(module.value(constant).unwrap().kind, ValueKind::Constant);
    stable(&module);
}

#[test]
fn global_blockaddress_and_its_function_can_be_removed_in_one_transaction() {
    let mut module = llvm_parse::parse_module("@saved = global ptr blockaddress(@dispatch, %dest)\ndefine void @dispatch() {\nentry:\n indirectbr ptr blockaddress(@dispatch, %dest), [label %dest]\ndest:\n ret void\n}\n").unwrap();
    let g = global(&module, "saved");
    let f = function(&module, "dispatch");
    let gv = module.global(g).unwrap().value;
    let fv = module.function(f).unwrap().value;
    let init = module.global(g).unwrap().initializer.unwrap();
    let address = module.operand(init).unwrap().value.unwrap();
    assert_eq!(module.erase_function(f), Err(IrError::LiveUses));
    assert_eq!(module.erase_global_values(&[gv, fv]), Ok(2));
    assert!(module.value(address).is_err());
    assert_eq!(module.values().count(), 0);
    stable(&module);
}

#[test]
fn erased_slots_do_not_participate_in_type_binding_attributes_comdats_or_layout_checks() {
    let mut module = Module::new();
    let named = module.declare_struct("pending").unwrap();
    let ty = module.named_type_ref(named).unwrap();
    let comdat = module.comdat_reference("unused").unwrap();
    let g = module
        .add_global_with_properties(
            "g",
            ty,
            false,
            true,
            GlobalProperties {
                comdat: Some(comdat),
                ..GlobalProperties::default()
            },
        )
        .unwrap();
    let gv = module.global(g).unwrap().value;
    assert_eq!(
        module
            .owner_operands(OperandOwner::Global(g))
            .unwrap()
            .count(),
        1
    );
    module.erase_global_values(&[gv]).unwrap();
    // The group remains context-owned and can be completed independently.
    module
        .define_comdat(comdat, llparse::llvm_ir::ComdatSelectionKind::Any)
        .unwrap();
    module
        .define_struct_body(named, vec![Type::Integer(32)], false)
        .unwrap();
    assert!(module.globals().next().is_none());
    let zero = module
        .add_constant_value(Type::Integer(32), Constant::Integer(0.into()))
        .unwrap();
    assert!(module.value(zero).is_ok());
    stable(&module);
}

#[test]
fn active_hints_survive_noops_and_failed_erasure_and_expire_after_success() {
    let mut module = llvm_parse::parse_module(
        "@g = global i32 1\n@a = global ptr @g\n@b = global ptr @g\nuselistorder ptr @g, { 1, 0 }\n"
    ).unwrap();
    let hint = module
        .items()
        .iter()
        .find_map(|item| match item {
            llparse::llvm_ir::ModuleItem::UseListOrder(id) => Some(*id),
            _ => None,
        })
        .unwrap();
    let g = global(&module, "g");
    let a = global(&module, "a");
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.erase_globals(&[]), Ok(0));
    assert!(module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.erase_global(g), Err(IrError::LiveUses));
    assert!(module.use_list_order_is_active(hint).unwrap());
    module.erase_global(a).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    stable(&module);
}
