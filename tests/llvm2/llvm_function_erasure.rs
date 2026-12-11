use llparse::llvm_ir::{
    BlockItem, FunctionDataKind, FunctionId, IrError, MetadataAsValueData, Module, Opcode, Type,
    ValueKind,
};
use llparse::{llvm_parse, llvm_print};

fn function(module: &Module, name: &str) -> FunctionId {
    module
        .functions()
        .find(|(_, f)| module.name_str(f.value).unwrap() == Some(name))
        .unwrap()
        .0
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
fn recursive_function_sets_retire_bodies_arguments_and_names_with_stable_survivors() {
    let mut module = llvm_parse::parse_module("declare void @external()\ndefine i32 @a(i32 %x) {\nentry:\n call void @external()\n %r = call i32 @b(i32 %x)\n ret i32 %r\n}\ndefine i32 @b(i32 %x) {\nentry:\n %r = call i32 @a(i32 %x)\n ret i32 %r\n}\ndefine void @keep() {\nentry:\n call void @external()\n ret void\n}\n").unwrap();
    let a = function(&module, "a");
    let b = function(&module, "b");
    let keep = function(&module, "keep");
    let external = function(&module, "external");
    let external_value = module.function(external).unwrap().value;
    let blocks: Vec<_> = [a, b]
        .into_iter()
        .flat_map(|f| module.function(f).unwrap().blocks())
        .copied()
        .collect();
    let instructions: Vec<_> = blocks
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions())
        .copied()
        .collect();
    let slots: Vec<_> = instructions
        .iter()
        .flat_map(|&i| module.instruction(i).unwrap().operands())
        .copied()
        .collect();
    let mut values: Vec<_> = [a, b]
        .into_iter()
        .flat_map(|f| {
            let f = module.function(f).unwrap();
            std::iter::once(f.value).chain(f.arguments().iter().copied())
        })
        .collect();
    values.extend(blocks.iter().map(|&b| module.block(b).unwrap().value));
    values.extend(
        instructions
            .iter()
            .filter_map(|&i| module.instruction(i).unwrap().result),
    );
    let survivor_uses: Vec<_> = module
        .value(external_value)
        .unwrap()
        .uses()
        .iter()
        .copied()
        .filter(|slot| !slots.contains(slot))
        .collect();
    let before = stable(&module);
    assert_eq!(module.erase_function(a), Err(IrError::LiveUses));
    assert_eq!(stable(&module), before);
    assert_eq!(module.erase_functions(&[b, a, b]), Ok(2));
    assert_eq!(
        module.functions().map(|(id, _)| id).collect::<Vec<_>>(),
        [external, keep]
    );
    assert_eq!(module.value(external_value).unwrap().uses(), survivor_uses);
    for value in values {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    for block in blocks {
        assert!(matches!(module.block(block), Err(IrError::InvalidHandle)));
    }
    for instruction in instructions {
        assert!(matches!(
            module.instruction(instruction),
            Err(IrError::InvalidHandle)
        ));
    }
    for slot in slots {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
    }
    assert!(module.named_global(b"a").is_none());
    assert!(module.named_global(b"b").is_none());
    assert_eq!(module.control_flow_graph(keep).unwrap().blocks().len(), 1);
    assert_eq!(
        llparse::llvm_transform::eliminate_dead_code_in_module(&mut module),
        Ok(0)
    );
    let fresh = module
        .add_function_signature("a", Type::Integer(32), false, true)
        .unwrap();
    assert_ne!(fresh, a);
    stable(&module);
}

#[test]
fn internal_blockaddress_graphs_retire_but_external_global_references_pin_the_set() {
    for global in [false, true] {
        let prefix = if global {
            "@saved = global ptr blockaddress(@dispatch, %dest)\n"
        } else {
            ""
        };
        let mut module = llvm_parse::parse_module(format!("{prefix}define void @dispatch() {{\nentry:\n indirectbr ptr blockaddress(@dispatch, %dest), [label %dest]\ndest:\n ret void\n}}\n")).unwrap();
        let f = function(&module, "dispatch");
        let entry = module.function(f).unwrap().blocks()[0];
        let branch = module.block(entry).unwrap().instructions()[0];
        let slot = module.instruction(branch).unwrap().operands()[0];
        let constant = module.operand(slot).unwrap().value.unwrap();
        if global {
            let before = stable(&module);
            assert_eq!(module.erase_function(f), Err(IrError::LiveUses));
            assert_eq!(stable(&module), before);
            let initializer = module.globals().next().unwrap().1.initializer.unwrap();
            let null = module
                .add_constant_value(
                    Type::Pointer { address_space: 0 },
                    llparse::llvm_ir::Constant::Null,
                )
                .unwrap();
            module.set_operand(initializer, null).unwrap();
        }
        module.erase_function(f).unwrap();
        assert!(matches!(
            module.value(constant),
            Err(IrError::InvalidHandle)
        ));
        assert_eq!(module.functions().count(), 0);
        stable(&module);
    }
}

#[test]
fn local_debug_wrappers_and_records_retire_while_context_metadata_survives() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\n #dbg_value(i32 %x, !0, !DIExpression(), !1)\n ret i32 %x\n}\n!0 = !{!\"variable\"}\n!1 = !{!\"location\"}\n").unwrap();
    let f = function(&module, "f");
    let b = module.function(f).unwrap().blocks()[0];
    let record = module
        .block(b)
        .unwrap()
        .items()
        .iter()
        .find_map(|item| match item {
            BlockItem::DebugRecord(id) => Some(*id),
            _ => None,
        })
        .unwrap();
    let wrapper = module
        .add_value_as_metadata(module.function(f).unwrap().arguments()[0])
        .unwrap();
    let unused = module
        .add_metadata_as_value(Some(f), MetadataAsValueData::String(b"local".to_vec()))
        .unwrap();
    let values: Vec<_> = module
        .values()
        .filter_map(|(id, v)| match v.kind {
            ValueKind::MetadataAsValue(w)
                if module.metadata_as_value(w).unwrap().scope() == Some(f) =>
            {
                Some(id)
            }
            _ => None,
        })
        .collect();
    module.erase_function(f).unwrap();
    assert!(matches!(
        module.debug_record(record),
        Err(IrError::InvalidHandle)
    ));
    for id in [wrapper, unused] {
        assert!(matches!(
            module.metadata_as_value(id),
            Err(IrError::InvalidHandle)
        ));
    }
    for value in values {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    let text = stable(&module);
    assert!(text.contains("!0 = !{!\"variable\"}"));
    assert!(!text.contains("define"));
}

#[test]
fn outside_metadata_and_calls_reject_without_mutating_any_selected_function() {
    for extra in [
        "!0 = !{ptr @target}\n",
        "define void @caller() {\nentry:\n call void @target()\n ret void\n}\n",
        "declare void @llvm.test.consume(metadata)\ndefine void @caller() {\nentry:\n call void @llvm.test.consume(metadata ptr @target)\n ret void\n}\n",
    ] {
        let mut module = llvm_parse::parse_module(format!(
            "declare void @first()\ndefine void @target() {{\nentry:\n ret void\n}}\n{extra}"
        ))
        .unwrap();
        let first = function(&module, "first");
        let target = function(&module, "target");
        let before = stable(&module);
        assert_eq!(
            module.erase_functions(&[first, target]),
            Err(IrError::LiveUses)
        );
        assert_eq!(stable(&module), before);
        assert_eq!(
            module.named_global(b"first"),
            Some(module.function(first).unwrap().value)
        );
    }
}

#[cfg(debug_assertions)]
#[test]
fn empty_foreign_stale_and_staged_sets_preserve_checked_handle_rules() {
    let mut module = Module::new();
    let a = module
        .add_function_signature("a", Type::Void, false, false)
        .unwrap();
    let b = module
        .add_function_signature("b", Type::Void, false, true)
        .unwrap();
    let value = module.function(a).unwrap().value;
    let mut foreign = Module::new();
    let other = foreign
        .add_function_signature("other", Type::Void, false, true)
        .unwrap();
    assert_eq!(module.erase_functions(&[]), Ok(0));
    assert!(module.erase_functions(&[a, other]).is_err());
    assert!(module.function(a).is_ok());
    assert_eq!(
        module.erase_function_declaration(a),
        Err(IrError::InvalidDeclaration)
    );
    let hint = module.reserve_use_list_order(Some(a), vec![1, 0]).unwrap();
    module.erase_functions(&[a, b]).unwrap();
    assert!(!module.use_list_order_is_active(hint).unwrap());
    assert_eq!(module.use_list_order(hint).unwrap().scope, None);
    assert!(module.erase_function(a).is_err());
    assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    stable(&module);
    let fresh = module
        .add_function_signature("a", Type::Void, false, false)
        .unwrap();
    let entry = module.append_block(fresh, Some("entry".into())).unwrap();
    module
        .append_instruction(entry, Opcode::Ret, None, 0)
        .unwrap();
    stable(&module);
}

#[test]
fn declarations_definitions_and_dependent_constant_chains_retire_together() {
    let mut module = Module::new();
    let a = module
        .add_function_signature("a", Type::Void, false, true)
        .unwrap();
    let b = module
        .add_function_signature("b", Type::Void, false, false)
        .unwrap();
    let entry = module.append_block(b, Some("entry".into())).unwrap();
    module
        .append_instruction(entry, Opcode::Ret, None, 0)
        .unwrap();
    let av = module.function(a).unwrap().value;
    let bv = module.function(b).unwrap().value;
    let cast = module
        .add_cast_constant(Type::Pointer { address_space: 0 }, Opcode::BitCast, av)
        .unwrap();
    let chain = module
        .add_cast_constant(
            Type::Pointer { address_space: 3 },
            Opcode::AddrSpaceCast,
            cast,
        )
        .unwrap();
    let pa = module
        .add_function_data(
            a,
            FunctionDataKind::Prefix,
            Type::Pointer { address_space: 0 },
        )
        .unwrap();
    let pb = module
        .add_function_data(
            b,
            FunctionDataKind::Prefix,
            Type::Pointer { address_space: 3 },
        )
        .unwrap();
    module.set_operands(&[(pa, bv), (pb, chain)]).unwrap();
    module.verify().unwrap();
    assert_eq!(module.erase_functions(&[a, b]), Ok(2));
    for value in [av, bv, cast, chain] {
        assert!(matches!(module.value(value), Err(IrError::InvalidHandle)));
    }
    for slot in [pa, pb] {
        assert!(matches!(module.operand(slot), Err(IrError::InvalidHandle)));
    }
    stable(&module);
}
