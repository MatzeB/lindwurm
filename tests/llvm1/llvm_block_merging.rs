use llparse::llvm_ir::TypeRef;
use llparse::{llvm_ir::*, llvm_parse, llvm_print};

fn block(module: &Module, name: &str) -> BlockId {
    module
        .functions()
        .flat_map(|(_, f)| f.blocks().iter().copied())
        .find(|&b| module.name_str(module.block(b).unwrap().value).unwrap() == Some(name))
        .unwrap()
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
fn native_merge_folds_phi_metadata_uses_and_preserves_surviving_handles() {
    let mut module = Module::new();
    let f = module
        .add_function_with_type("f", Type::Integer(32))
        .unwrap();
    let x = module
        .add_argument(f, Type::Integer(32), Some("x".into()))
        .unwrap();
    let entry = module.append_block(f, Some("entry".into())).unwrap();
    let body = module.append_block(f, Some("body".into())).unwrap();
    let label = module.block(body).unwrap().value;
    let branch = module
        .append_instruction_with_operands(entry, Opcode::Br, None, InstructionData::Plain, &[label])
        .unwrap();
    let phi = module
        .append_instruction_with_operands(
            body,
            Opcode::Phi,
            Some((TypeRef::I32, Some("p".into()))),
            InstructionData::Phi(FastMathFlags::default()),
            &[x, module.block(entry).unwrap().value],
        )
        .unwrap();
    let phi_value = module.instruction(phi).unwrap().result.unwrap();
    let list = module
        .add_debug_argument_list(&[phi_value, phi_value])
        .unwrap();
    module
        .add_metadata_as_value(Some(f), MetadataAsValueData::Node(list))
        .unwrap();
    let sum = module
        .append_instruction_with_operands(
            body,
            Opcode::Add,
            Some((TypeRef::I32, Some("sum".into()))),
            InstructionData::IntegerArithmetic(IntegerFlags::default()),
            &[phi_value, x],
        )
        .unwrap();
    let result = module.instruction(sum).unwrap().result.unwrap();
    let ret = module
        .append_instruction_with_operands(
            body,
            Opcode::Ret,
            None,
            InstructionData::Plain,
            &[result],
        )
        .unwrap();
    let slots = module.instruction(sum).unwrap().operands().to_vec();
    let phi_slots = module.instruction(phi).unwrap().operands().to_vec();
    let list_slots: Vec<_> = module
        .owner_operands(OperandOwner::Metadata(list))
        .unwrap()
        .collect();
    module.verify().unwrap();
    assert_eq!(module.merge_block_into_predecessor(body), Ok(Some(entry)));
    assert_eq!(module.function(f).unwrap().blocks(), &[entry]);
    assert_eq!(module.block(entry).unwrap().instructions(), &[sum, ret]);
    assert_eq!(module.instruction(sum).unwrap().operands(), slots);
    assert_eq!(module.instruction(sum).unwrap().result, Some(result));
    assert_eq!(module.instruction(sum).unwrap().parent, entry);
    assert_eq!(module.operand(slots[0]).unwrap().value, Some(x));
    assert_eq!(module.debug_argument_list(list), Ok(Some(vec![x, x])));
    assert_eq!(
        module
            .owner_operands(OperandOwner::Metadata(list))
            .unwrap()
            .collect::<Vec<_>>(),
        list_slots
    );
    assert_eq!(module.name_str(result).unwrap(), Some("sum"));
    for id in [branch, phi] {
        assert!(module.instruction(id).is_err());
    }
    for slot in phi_slots {
        assert!(module.operand(slot).is_err());
    }
    assert!(module.block(body).is_err());
    assert!(module.value(label).is_err());
    assert!(module.value(phi_value).is_err());
    stable(&module);
}

#[test]
fn parallel_switch_edges_and_repeated_successor_phi_labels_are_contracted() {
    let mut module = llvm_parse::parse_module(
        r#"
define i32 @f(i32 %x) {
entry:
 switch i32 %x, label %body [i32 0, label %body i32 1, label %body]
body:
 %a = phi i32 [%x, %entry], [%x, %entry], [%x, %entry]
 switch i32 %a, label %join [i32 0, label %join]
join:
 %b = phi i32 [%a, %body], [%a, %body]
 ret i32 %b
}
"#,
    )
    .unwrap();
    let (entry, body, join) = (
        block(&module, "entry"),
        block(&module, "body"),
        block(&module, "join"),
    );
    let phi = module.block(join).unwrap().instructions()[0];
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    assert_eq!(module.merge_block_into_predecessor(body), Ok(Some(entry)));
    assert_eq!(module.successors(entry).unwrap(), [join, join]);
    assert_eq!(module.instruction(phi).unwrap().operands(), slots);
    for incoming in module.instruction(phi).unwrap().phi_incomings().unwrap() {
        assert_eq!(
            module.operand(incoming.predecessor).unwrap().value,
            Some(module.block(entry).unwrap().value)
        );
    }
    stable(&module);
    assert_eq!(module.merge_block_into_predecessor(join), Ok(Some(entry)));
    assert_eq!(module.block(entry).unwrap().instructions().len(), 1);
    stable(&module);
}

#[test]
fn merging_a_latch_relabels_header_backedges_and_keeps_recurrence_identity() {
    let mut module = llvm_parse::parse_module("define i32 @f(i32 %x) {\nentry:\n br label %header\nheader:\n %iv = phi i32 [0, %entry], [%next, %latch]\n br label %latch\nlatch:\n %next = add i32 %iv, 1\n %c = icmp eq i32 %next, %x\n br i1 %c, label %exit, label %header\nexit:\n ret i32 %next\n}\n").unwrap();
    let (header, latch) = (block(&module, "header"), block(&module, "latch"));
    let phi = module.block(header).unwrap().instructions()[0];
    let next = module.block(latch).unwrap().instructions()[0];
    let result = module.instruction(next).unwrap().result;
    let slots = module.instruction(phi).unwrap().operands().to_vec();
    assert_eq!(module.merge_block_into_predecessor(latch), Ok(Some(header)));
    assert_eq!(module.instruction(next).unwrap().result, result);
    assert_eq!(module.instruction(phi).unwrap().operands(), slots);
    assert_eq!(
        module.operand(slots[3]).unwrap().value,
        Some(module.block(header).unwrap().value)
    );
    stable(&module);
}

#[test]
fn split_then_merge_restores_source_and_debug_records_keep_identity_order_and_parent() {
    let mut module =
        llvm_parse::parse_module(include_str!("../fixtures/value_graph_debug_records.ll")).unwrap();
    let f = module.functions().next().unwrap().0;
    let entry = module.function(f).unwrap().blocks()[0];
    let original_instructions = module.block(entry).unwrap().instructions().to_vec();
    let original_items = module.block(entry).unwrap().items().to_vec();
    let before = stable(&module);
    let split = module
        .split_block_before(original_instructions[0], Some("split".into()))
        .unwrap();
    let moved_records: Vec<_> = module
        .block(split)
        .unwrap()
        .items()
        .iter()
        .filter_map(|item| match item {
            BlockItem::DebugRecord(id) => Some(*id),
            _ => None,
        })
        .collect();
    assert!(!moved_records.is_empty());
    assert_eq!(module.merge_block_into_predecessor(split), Ok(Some(entry)));
    assert_eq!(
        module.block(entry).unwrap().instructions(),
        original_instructions
    );
    assert_eq!(module.block(entry).unwrap().items(), original_items);
    for id in moved_records {
        assert_eq!(module.debug_record(id).unwrap().parent, entry);
    }
    assert_eq!(stable(&module), before);
}

#[test]
fn ineligible_cfgs_and_address_taken_blocks_preserve_the_entire_context() {
    let sources = [
        ("define void @f() {\nentry:\n ret void\n}\n", "entry"),
        (
            "define void @f() {\nentry:\n ret void\ndead:\n br label %dead\n}\n",
            "dead",
        ),
        (
            "define void @f(i1 %c) {\nentry:\n br i1 %c, label %left, label %join\nleft:\n br label %join\njoin:\n ret void\n}\n",
            "join",
        ),
        (
            "define void @f(i1 %c) {\nentry:\n br i1 %c, label %body, label %exit\nbody:\n ret void\nexit:\n ret void\n}\n",
            "body",
        ),
        (
            "@address = global ptr blockaddress(@f, %body)\ndefine void @f() {\nentry:\n br label %body\nbody:\n ret void\n}\n",
            "body",
        ),
        (
            "define void @f() {\nentry:\n indirectbr ptr blockaddress(@f, %body), [label %body]\nbody:\n ret void\n}\n",
            "body",
        ),
    ];
    for (source, name) in sources {
        let mut module = llvm_parse::parse_module(source).unwrap();
        let id = block(&module, name);
        let before = format!("{module:?}");
        assert_eq!(module.merge_block_into_predecessor(id), Ok(None));
        assert_eq!(format!("{module:?}"), before);
        stable(&module);
    }
}

#[cfg(debug_assertions)]
#[test]
fn foreign_and_retired_handles_fail_without_changing_a_valid_context() {
    let source = "define void @f() {\nentry:\n br label %body\nbody:\n ret void\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let foreign = llvm_parse::parse_module(source).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.merge_block_into_predecessor(block(&foreign, "body")),
        Err(IrError::ForeignHandle)
    );
    assert_eq!(format!("{module:?}"), before);
    let body = block(&module, "body");
    module.merge_block_into_predecessor(body).unwrap();
    let before = format!("{module:?}");
    assert_eq!(
        module.merge_block_into_predecessor(body),
        Err(IrError::InvalidHandle)
    );
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn unreachable_phi_chains_are_resolved_and_cycles_decline_without_changes() {
    let source = "define i32 @f(i32 %x) {\nentry:\n ret i32 %x\npred:\n br label %body\nbody:\n %a = phi i32 [%x, %pred]\n %b = phi i32 [%a, %pred]\n ret i32 %b\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let (body, pred) = (block(&module, "body"), block(&module, "pred"));
    assert_eq!(module.merge_block_into_predecessor(body), Ok(Some(pred)));
    assert_eq!(module.block(pred).unwrap().instructions().len(), 1);
    stable(&module);
    for source in [
        source.replace("[%x, %pred]", "[%a, %pred]"),
        source.replace("[%x, %pred]", "[%b, %pred]"),
    ] {
        let mut module = llvm_parse::parse_module(&source).unwrap();
        let body = block(&module, "body");
        let before = format!("{module:?}");
        assert_eq!(module.merge_block_into_predecessor(body), Ok(None));
        assert_eq!(format!("{module:?}"), before);
        stable(&module);
    }
}

#[test]
fn invoke_normal_destinations_are_ineligible_and_invalid_input_is_rejected_atomically() {
    let source = "declare void @callee()\ndeclare i32 @personality(...)\ndefine void @f() personality ptr @personality {\nentry:\n invoke void @callee() to label %body unwind label %unwind\nbody:\n ret void\nunwind:\n %lp = landingpad {ptr, i32} cleanup\n resume {ptr, i32} %lp\n}\n";
    let mut module = llvm_parse::parse_module(source).unwrap();
    let body = block(&module, "body");
    let before = format!("{module:?}");
    assert_eq!(module.merge_block_into_predecessor(body), Ok(None));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
    let mut module = llvm_parse::parse_module_unverified(
        "define void @f() {\nentry:\n br label %body\nbody:\n %a = add i32 1, 2\n}\n",
    )
    .unwrap();
    let body = block(&module, "body");
    let before = format!("{module:?}");
    assert!(module.merge_block_into_predecessor(body).is_err());
    assert_eq!(format!("{module:?}"), before);
}

#[test]
fn convergence_loop_hearts_retain_their_block_boundary() {
    let mut module = llvm_parse::parse_module("declare token @llvm.experimental.convergence.entry()\ndeclare token @llvm.experimental.convergence.loop()\ndeclare void @conv() convergent\ndefine void @f() convergent {\nentry:\n %e = call token @llvm.experimental.convergence.entry()\n br label %body\nbody:\n %l = call token @llvm.experimental.convergence.loop() [\"convergencectrl\"(token %e)]\n call void @conv() [\"convergencectrl\"(token %l)]\n ret void\n}\n").unwrap();
    let body = block(&module, "body");
    let before = format!("{module:?}");
    assert_eq!(module.merge_block_into_predecessor(body), Ok(None));
    assert_eq!(format!("{module:?}"), before);
    stable(&module);
}
