use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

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
fn deleting_recursive_loop_bodies_preserves_symbols_parameters_and_callers() {
    let mut module = llvm_parse::parse_module("$group = comdat any\n@fp = global ptr @f\ndeclare i32 @external(i32)\ndeclare i32 @personality(...)\ndefine internal i32 @f(i32 %x) #0 comdat($group) prefix i32 7 prologue i32 8 personality ptr @personality !annotation !0 {\nentry:\n %sum = add i32 %x, %x\n #dbg_value(i32 %sum, !1, !DIExpression(), !2)\n %r = call i32 @external(i32 %sum)\n br label %loop\nloop:\n %i = phi i32 [ %r, %entry ], [ %n, %loop ]\n %n = add i32 %i, 1\n %done = icmp eq i32 %n, 10\n br i1 %done, label %exit, label %loop\nexit:\n %recursive = call i32 @f(i32 %n)\n ret i32 %recursive\n}\ndefine i32 @caller(i32 %x) {\nentry:\n %r = call i32 @f(i32 %x)\n %s = call i32 @external(i32 %r)\n ret i32 %s\n}\nattributes #0 = { nounwind willreturn }\n!0 = !{!\"annotation\"}\n!1 = !{!\"variable\"}\n!2 = !{!\"location\"}\n").unwrap();
    let f = function(&module, "f");
    let original = module.function(f).unwrap();
    let value = original.value;
    let args = original.arguments().to_vec();
    let groups = original.attribute_groups().to_vec();
    let blocks = original.blocks().to_vec();
    let instructions: Vec<_> = blocks
        .iter()
        .flat_map(|&b| module.block(b).unwrap().instructions().iter().copied())
        .collect();
    let records: Vec<_> = blocks
        .iter()
        .flat_map(|&b| module.block(b).unwrap().items())
        .filter_map(|item| {
            if let BlockItem::DebugRecord(record) = *item {
                Some(record)
            } else {
                None
            }
        })
        .collect();
    let slots: Vec<_> = instructions
        .iter()
        .flat_map(|&i| module.instruction(i).unwrap().operands().iter().copied())
        .chain(
            records
                .iter()
                .flat_map(|&r| module.debug_record(r).unwrap().operands().iter().copied()),
        )
        .chain(original.data().iter().map(|data| data.operand))
        .collect();
    let mut retired_values: Vec<_> = blocks
        .iter()
        .map(|&b| module.block(b).unwrap().value)
        .chain(
            instructions
                .iter()
                .filter_map(|&i| module.instruction(i).unwrap().result),
        )
        .collect();
    let wrappers: Vec<_> = module
        .values()
        .filter_map(|(id, value)| {
            let ValueKind::MetadataAsValue(wrapper) = value.kind else {
                return None;
            };
            let MetadataAsValueData::Value { operand, .. } =
                module.metadata_as_value(wrapper).unwrap().data()
            else {
                return None;
            };
            module
                .operand(*operand)
                .unwrap()
                .value
                .is_some_and(|value| retired_values.contains(&value))
                .then_some(id)
        })
        .collect();
    retired_values.extend(wrappers);
    let items = module.items().to_vec();
    let survivors: Vec<_> = module
        .values()
        .filter(|(id, _)| !retired_values.contains(id))
        .map(|(id, v)| {
            (
                id,
                v.uses()
                    .iter()
                    .copied()
                    .filter(|slot| !slots.contains(slot))
                    .collect::<Vec<_>>(),
            )
        })
        .collect();
    stable(&module);
    assert_eq!(module.delete_function_body(f), Ok(3));
    let declaration = module.function(f).unwrap();
    assert!(declaration.declaration);
    assert_eq!(declaration.value, value);
    assert_eq!(declaration.arguments(), args);
    assert_eq!(declaration.attribute_groups(), groups);
    assert!(declaration.blocks().is_empty());
    assert!(declaration.data().is_empty());
    assert!(declaration.metadata().is_empty());
    assert_eq!(declaration.properties().linkage, Linkage::External);
    assert_eq!(declaration.properties().comdat, None);
    assert_eq!(module.items(), items);
    for (id, uses) in survivors {
        assert_eq!(module.value(id).unwrap().uses(), uses);
    }
    for id in blocks {
        assert!(module.block(id).is_err());
    }
    for id in instructions {
        assert!(module.instruction(id).is_err());
    }
    for id in records {
        assert!(module.debug_record(id).is_err());
    }
    for id in slots {
        assert!(module.operand(id).is_err());
    }
    for id in retired_values {
        assert!(module.value(id).is_err());
    }
    let output = stable(&module);
    assert!(output.contains("declare i32 @f(i32 %x) #0"));
    let before = format!("{module:?}");
    assert_eq!(module.delete_function_body(f), Ok(0));
    assert_eq!(format!("{module:?}"), before);
    let entry = module
        .begin_function_definition(f, Some("replacement".into()))
        .unwrap();
    module
        .append_instruction_with_operands(
            entry,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[args[0]],
        )
        .unwrap();
    stable(&module);
}

#[test]
fn internal_blockaddresses_retire_but_external_ones_pin_the_body() {
    for external in [false, true] {
        let prefix = if external {
            "@saved = global ptr blockaddress(@f, %dest)\n"
        } else {
            ""
        };
        let mut module = llvm_parse::parse_module(format!("{prefix}define void @f() {{\nentry:\n indirectbr ptr blockaddress(@f, %dest), [label %dest]\ndest:\n ret void\n}}\n")).unwrap();
        let f = function(&module, "f");
        let block = module.function(f).unwrap().blocks()[0];
        let branch = module.block(block).unwrap().instructions()[0];
        let constant = module
            .operand(module.instruction(branch).unwrap().operands()[0])
            .unwrap()
            .value
            .unwrap();
        let before = format!("{module:?}");
        if external {
            assert_eq!(module.delete_function_body(f), Err(IrError::LiveUses));
            assert_eq!(format!("{module:?}"), before);
        } else {
            assert_eq!(module.delete_function_body(f), Ok(2));
            assert!(module.value(constant).is_err());
        }
        stable(&module);
    }
}

#[test]
fn alias_and_ifunc_definition_users_require_repair_before_demotion() {
    for symbol in [
        "@a = alias ptr (), ptr @resolver\n",
        "@dynamic = ifunc void (), ptr @resolver\n",
        "@dynamic = ifunc void (), ptr bitcast (ptr @resolver to ptr)\n",
    ] {
        let mut module = llvm_parse::parse_module(format!(
            "{symbol}define ptr @resolver() {{\nentry:\n ret ptr null\n}}\n"
        ))
        .unwrap();
        let resolver = function(&module, "resolver");
        let before = format!("{module:?}");
        assert_eq!(
            module.delete_function_body(resolver),
            Err(IrError::LiveUses)
        );
        assert_eq!(format!("{module:?}"), before);
        let symbol = module.indirect_symbols().next().unwrap().0;
        module.erase_indirect_symbol(symbol).unwrap();
        assert_eq!(module.delete_function_body(resolver), Ok(1));
        stable(&module);
    }
}

#[cfg(debug_assertions)]
#[test]
fn properties_and_handle_failures_preserve_complete_bodies() {
    let mut module =
        llvm_parse::parse_module("define internal void @f() {\nentry:\n ret void\n}\n").unwrap();
    let f = function(&module, "f");
    let original = module.function(f).unwrap().properties().clone();
    let before = format!("{module:?}");
    assert_eq!(
        module.delete_function_body_with_properties(f, original.clone()),
        Err(IrError::InvalidFunctionProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    let mut properties = original;
    properties.linkage = Linkage::ExternWeak;
    properties.dll_storage = DllStorage::Import;
    assert_eq!(
        module.delete_function_body_with_properties(f, properties),
        Ok(1)
    );
    stable(&module);
    let mut other = Module::new();
    let foreign = other.add_function("foreign");
    let before = format!("{module:?}");
    assert_eq!(
        module.delete_function_body(foreign),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    module.erase_function_declaration(f).unwrap();
    assert_eq!(module.delete_function_body(f), Err(IrError::InvalidHandle));
}

#[test]
fn local_result_wrappers_retire_while_argument_only_scopes_survive() {
    let mut module = llvm_parse::parse_module("declare void @llvm.test.consume(metadata)\ndefine void @f(i32 %x) {\nentry:\n %sum = add i32 %x, 1\n call void @llvm.test.consume(metadata i32 %sum)\n ret void\n}\n").unwrap();
    let f = function(&module, "f");
    let arg = module.function(f).unwrap().arguments()[0];
    let block = module.function(f).unwrap().blocks()[0];
    let sum = module
        .instruction(module.block(block).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
    let local_wrapper = module
        .values()
        .find_map(|(_, value)| {
            let ValueKind::MetadataAsValue(wrapper) = value.kind else {
                return None;
            };
            let MetadataAsValueData::Value { operand, .. } =
                module.metadata_as_value(wrapper).unwrap().data()
            else {
                return None;
            };
            (module.operand(*operand).unwrap().value == Some(sum)).then_some(wrapper)
        })
        .unwrap();
    let arg_wrapper = module.add_value_as_metadata(arg).unwrap();
    let scope_only = module
        .add_metadata_as_value(Some(f), MetadataAsValueData::String(b"scope".to_vec()))
        .unwrap();
    assert_eq!(module.delete_function_body(f), Ok(1));
    assert!(module.metadata_as_value(local_wrapper).is_err());
    assert_eq!(
        module.metadata_as_value(arg_wrapper).unwrap().scope(),
        Some(f)
    );
    assert_eq!(
        module.metadata_as_value(scope_only).unwrap().scope(),
        Some(f)
    );
    stable(&module);
}

#[test]
fn context_metadata_local_uses_pin_a_body_until_explicitly_repaired() {
    let mut module = llvm_parse::parse_module(
        "define i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, 1\n ret i32 %sum\n}\n",
    )
    .unwrap();
    let f = function(&module, "f");
    let block = module.function(f).unwrap().blocks()[0];
    let sum = module
        .instruction(module.block(block).unwrap().instructions()[0])
        .unwrap()
        .result
        .unwrap();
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
            &[(slot, sum)],
        )
        .unwrap();
    let before = format!("{module:?}");
    assert_eq!(module.delete_function_body(f), Err(IrError::LiveUses));
    assert_eq!(format!("{module:?}"), before);
    let undef = module
        .add_constant_value(Type::Integer(32), Constant::Undef)
        .unwrap();
    module.set_operand(slot, undef).unwrap();
    assert_eq!(module.delete_function_body(f), Ok(1));
    assert!(module.metadata_node(node).is_ok());
    stable(&module);
}

#[test]
fn staged_bodies_and_noop_declarations_keep_lifecycle_operations_composable() {
    let mut module = Module::new();
    let f = module.add_function("f");
    let argument = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    assert_eq!(module.delete_function_body(f), Ok(0));
    assert!(module.function(f).unwrap().declaration);
    assert!(module.value(argument).is_ok());
    let before = format!("{module:?}");
    assert_eq!(module.delete_function_body(f), Ok(0));
    assert_eq!(format!("{module:?}"), before);
    let entry = module.begin_function_definition(f, None).unwrap();
    let unfilled = module
        .append_instruction(
            entry,
            Opcode::Add,
            Some((TypeRef::I32, Some("unfinished".into()))),
            2,
        )
        .unwrap();
    let slots = module.instruction(unfilled).unwrap().operands().to_vec();
    module.set_operand(slots[0], argument).unwrap();
    assert_eq!(module.delete_function_body(f), Ok(1));
    for slot in slots {
        assert!(module.operand(slot).is_err());
    }
    stable(&module);
}

#[test]
fn body_hints_expire_on_success_and_survive_rejected_edits_and_declaration_noops() {
    let mut module = llvm_parse::parse_module("@saved = global ptr @f\ndefine i32 @f(i32 %x) {\nentry:\n %sum = add i32 %x, %x\n ret i32 %sum\n uselistorder i32 %x, { 1, 0 }\n}\ndefine i32 @caller(i32 %x) {\nentry:\n %r = call i32 @f(i32 %x)\n ret i32 %r\n}\nuselistorder ptr @f, { 1, 0 }\n").unwrap();
    let f = function(&module, "f");
    let before = format!("{module:?}");
    assert!(stable(&module).contains("uselistorder"));
    let properties = FunctionProperties {
        linkage: Linkage::Internal,
        ..FunctionProperties::default()
    };
    assert_eq!(
        module.delete_function_body_with_properties(f, properties),
        Err(IrError::InvalidFunctionProperties)
    );
    assert_eq!(format!("{module:?}"), before);
    assert_eq!(module.delete_function_body(f), Ok(1));
    assert!(!stable(&module).contains("uselistorder"));

    let mut module = llvm_parse::parse_module("@saved = global ptr @f\ndeclare extern_weak void @f()\ndefine void @caller() {\nentry:\n call void @f()\n ret void\n}\nuselistorder ptr @f, { 1, 0 }\n").unwrap();
    let f = function(&module, "f");
    let before = format!("{module:?}");
    assert_eq!(module.delete_function_body(f), Ok(0));
    assert_eq!(format!("{module:?}"), before);
    assert!(stable(&module).contains("uselistorder"));
    assert_eq!(
        module.function(f).unwrap().properties().linkage,
        Linkage::ExternWeak
    );
}

/// Only a '}' ends a function body: one that runs to the end of the file is rejected, as
/// llvm-as does, after a terminator, inside a block or right after a label (Python's
/// `parser.function_headers.t`).
#[test]
fn a_body_that_runs_to_the_end_of_the_file_is_rejected() {
    for (source, line) in [
        ("define void @f() {\n  ret void\n", 3),
        ("define void @f() {\n", 2),
        ("define i32 @f() {\n  %x = add i32 1, 2\n", 3),
        ("define void @f() {\n  br label %b\nb:\n", 4),
        (
            "define void @f() {\n  ret void\n}\ndefine void @g() {\n  ret void\n",
            6,
        ),
    ] {
        let error = llparse::llvm_parse::parse(source).unwrap_err();
        assert_eq!(error.line, line, "{source}");
        assert_eq!(
            error.message, "Found end of file when expecting more instructions",
            "{source}"
        );
    }
}
